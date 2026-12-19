-- Access to the Onyx content providers through JNI, from KOReader's own process.
local ffi = require("ffi")
local logic = require("onyxsync_logic")

local M = {}
local env

local function toLua(jstring)
    if jstring == nil then return nil end
    local chars = env[0].GetStringUTFChars(env, jstring, nil)
    local value = ffi.string(chars)
    env[0].ReleaseStringUTFChars(env, jstring, chars)
    return logic.fromModifiedUtf8(value)
end

-- A pending Java exception aborts the whole process on the next JNI call:
-- turn it into a Lua error right away.
local function check(what)
    if env[0].ExceptionCheck(env) == 0 then return end
    local exception = env[0].ExceptionOccurred(env)
    env[0].ExceptionClear(env)
    local class = env[0].GetObjectClass(env, exception)
    local to_string = env[0].GetMethodID(env, class, "toString", "()Ljava/lang/String;")
    local message = toLua(env[0].CallObjectMethod(env, exception, to_string))
    env[0].ExceptionClear(env)
    error(what .. ": " .. tostring(message), 0)
end

local function str(value)
    if value == nil then return nil end
    return env[0].NewStringUTF(env, logic.toModifiedUtf8(value))
end

local function class(name)
    local found = env[0].FindClass(env, name)
    check("FindClass " .. name)
    return found
end

local function call(kind, object, name, signature, ...)
    local id = env[0].GetMethodID(env, env[0].GetObjectClass(env, object), name, signature)
    check("GetMethodID " .. name)
    local result = env[0]["Call" .. kind .. "Method"](env, object, id, ...)
    check(name)
    return result
end

local function new(class_name, signature, ...)
    local target = class(class_name)
    local id = env[0].GetMethodID(env, target, "<init>", signature)
    check("constructor of " .. class_name)
    local result = env[0].NewObject(env, target, id, ...)
    check("new " .. class_name)
    return result
end

local function static(class_name, name, signature, ...)
    local target = class(class_name)
    local id = env[0].GetStaticMethodID(env, target, name, signature)
    check("GetStaticMethodID " .. name)
    local result = env[0].CallStaticObjectMethod(env, target, id, ...)
    check(name)
    return result
end

-- Local references created by fn are freed on exit, except the returned one
local function frame(fn)
    if env[0].PushLocalFrame(env, 64) ~= 0 then error("PushLocalFrame failed", 0) end
    local ok, result = pcall(fn)
    local kept = env[0].PopLocalFrame(env, ok and result or nil)
    if not ok then error(result, 0) end
    return kept
end

local function stringArray(values)
    local array = env[0].NewObjectArray(env, #values, class("java/lang/String"), nil)
    for i, value in ipairs(values) do
        env[0].SetObjectArrayElement(env, array, i - 1, str(value))
    end
    return array
end

-- Varargs: integers need an exact C type, floats are promoted to double
local BOXES = {
    int = { "java/lang/Integer", "(I)Ljava/lang/Integer;", "jint" },
    long = { "java/lang/Long", "(J)Ljava/lang/Long;", "jlong" },
    float = { "java/lang/Float", "(F)Ljava/lang/Float;" },
}

local function contentValues(values)
    return frame(function()
        local result = new("android/content/ContentValues", "()V")
        for _, item in ipairs(values) do
            local key, kind, value = item[1], item[2], item[3]
            local boxed, type_name = nil, "String"
            if kind == "string" then
                boxed = str(value)
            else
                local box = BOXES[kind]
                type_name = box[1]:match("[^/]+$")
                boxed = static(box[1], "valueOf", box[2], box[3] and ffi.cast(box[3], value) or value)
            end
            call("Void", result, "put", "(Ljava/lang/String;Ljava/lang/" .. type_name .. ";)V", str(key), boxed)
        end
        return result
    end)
end

local function withEnv(fn)
    local android = require("android")
    local ok, result = android.jni:context(android.app.activity.vm, function(jni)
        env = jni.env
        local ok, result = pcall(function()
            local value
            frame(function() value = fn(android.app.activity.clazz) end)
            return value
        end)
        env = nil
        return ok, result
    end)
    if not ok then error(result, 0) end
    return result
end

-- A fresh unstable client per operation: if Onyx kills or freezes its provider,
-- KOReader is not killed with it and the next call reconnects.
-- SPEC: OnyxsyncLite/Sync.I01
local function withClient(url, fn)
    return withEnv(function(activity)
        local uri = static("android/net/Uri", "parse", "(Ljava/lang/String;)Landroid/net/Uri;", str(url))
        local resolver = call("Object", activity, "getContentResolver", "()Landroid/content/ContentResolver;")
        local client = call("Object", resolver, "acquireUnstableContentProviderClient",
            "(Landroid/net/Uri;)Landroid/content/ContentProviderClient;", uri)
        if client == nil then error("no provider for " .. url, 0) end
        local ok, result = pcall(fn, client, uri)
        pcall(call, "Void", client, "close", "()V")
        if not ok then error(result, 0) end
        return result
    end)
end

function M.query(url, columns, selection, args)
    return withClient(url, function(client, uri)
        local cursor = call("Object", client, "query",
            "(Landroid/net/Uri;[Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Landroid/database/Cursor;",
            uri, stringArray(columns), str(selection), stringArray(args), nil)
        if cursor == nil then error("no cursor for " .. url, 0) end
        local rows = {}
        local ok, err = pcall(function()
            while call("Boolean", cursor, "moveToNext", "()Z") ~= 0 do
                local row = {}
                for i, column in ipairs(columns) do
                    frame(function()
                        row[column] = toLua(call("Object", cursor, "getString", "(I)Ljava/lang/String;",
                            ffi.cast("jint", i - 1)))
                    end)
                end
                table.insert(rows, row)
            end
        end)
        call("Void", cursor, "close", "()V")
        if not ok then error(err, 0) end
        return rows
    end)
end

function M.update(url, values, selection, args)
    return withClient(url, function(client, uri)
        return call("Int", client, "update",
            "(Landroid/net/Uri;Landroid/content/ContentValues;Ljava/lang/String;[Ljava/lang/String;)I",
            uri, contentValues(values), str(selection), stringArray(args))
    end)
end

function M.insert(url, values)
    withClient(url, function(client, uri)
        call("Object", client, "insert", "(Landroid/net/Uri;Landroid/content/ContentValues;)Landroid/net/Uri;",
            uri, contentValues(values))
    end)
end

function M.bulkInsert(url, list)
    return withClient(url, function(client, uri)
        local array = env[0].NewObjectArray(env, #list, class("android/content/ContentValues"), nil)
        for i, values in ipairs(list) do
            local item = contentValues(values)
            env[0].SetObjectArrayElement(env, array, i - 1, item)
            env[0].DeleteLocalRef(env, item)
        end
        return call("Int", client, "bulkInsert", "(Landroid/net/Uri;[Landroid/content/ContentValues;)I", uri, array)
    end)
end

function M.refreshWidget()
    withEnv(function(activity)
        local intent = new("android/content/Intent", "(Ljava/lang/String;)V",
            str("com.onyx.statisticswidget.action.UPDATE"))
        call("Void", activity, "sendBroadcast", "(Landroid/content/Intent;)V", intent)
    end)
end

return M
