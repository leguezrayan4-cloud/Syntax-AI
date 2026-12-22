# Widget « Rappels » de Syntax

Le widget est déclaré dans `project.yml` : le build GitHub Actions le compile tout seul.
Rien à faire à la main dans Xcode.

- Le groupe d'application partagé est `group.com.leguezrayan.syntax` (défini dans `project.yml` pour l'app et le widget, et dans `Syntax/WidgetShared.swift`).
- Le widget demande iOS 17 minimum (il n'affecte pas l'app, qui reste en iOS 16).
- À chaque changement de rappel, l'app écrit ses 3 prochains rappels dans le groupe partagé et demande au widget de se rafraîchir.

Limite : avec un compte Apple gratuit (AltStore / Sideloadly), le partage de groupe peut être refusé. Si le widget n'affiche rien après installation, c'est probablement là.
