# onyxsync-lite

Plugin KOReader pour les liseuses Onyx BOOX : envoie la progression et le temps de lecture vers
la bibliothèque et les statistiques Onyx. **Aucune application Android à installer.**

## Ce qu'il fait

- Met à jour la progression, le statut (en cours, terminé) et la date de dernière lecture.
- Recopie le temps passé par page depuis les statistiques de KOReader, sans doublon.
- Synchronise toutes les 5 pages, à la fermeture, à la mise en veille et en fin de livre.
- Synchronise à la demande un dossier et ses sous-dossiers.

Il ne remet jamais un livre à « non lu », et le scan d'un dossier n'écrase pas une lecture plus
récente connue d'Onyx.

## Installation

1. Téléchargez `onyxsync-lite.koplugin.zip` depuis la dernière release.
2. Décompressez-le dans `koreader/plugins/` sur la liseuse.
3. Redémarrez KOReader.

Depuis un PC avec ADB : `./install.ps1`.

Le menu est dans **Outils → Synchro Onyx**. Le plugin de statistiques de KOReader doit être actif
pour le temps de lecture. Désactivez `onyxbooxsync` s'il est installé.

## En cas de problème

**Voir le journal des erreurs** dans le menu (fichier `koreader/onyxsync-lite/errors.log`).
Un livre absent de la bibliothèque Onyx n'est pas synchronisé.

## Limites

- Testé sur une seule liseuse : BOOX Go 10.3 Gen 2, Android 15, KOReader v2026.07.2.
- Pour le scan d'un dossier, la date de lecture est celle du fichier de suivi KOReader (`.sdr`).
- Les bases Onyx ne sont pas une interface publique : une mise à jour BOOX peut les modifier.

## Développement

```sh
luajit tests/test.lua   # ou : pandoc lua tests/test.lua
```

La vérification sur liseuse est dans `tests/device/`. Pour publier : changez la version dans
`_meta.lua`, commitez, puis poussez le tag `vX.Y.Z`.

## Licence

MIT. Dérivé de [onyxbooxsync.koplugin](https://github.com/Tukks/onyxbooxsync.koplugin) de Tukks,
qui a décrit l'accès aux bases Onyx.
