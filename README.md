# Antigravity Buddy (Touch Bar macOS)

Compagnon natif ultra-léger en Swift/AppKit pour afficher l'état en direct d'Antigravity sur la Touch Bar (inspiré de `claude-buddy`).

## Installation

```bash
cd ~/Documents/antigravity-buddy
./install.sh          # Compile, installe dans /Applications et lance l'app
./install.sh --login  # Idem + lancement automatique à l'ouverture de session
```

## Désinstallation propre

- **Depuis l'app** : icône `✦` dans la barre de menus → **Désinstaller proprement…**
- **Ou en terminal** :
  ```bash
  ~/Documents/antigravity-buddy/install.sh --uninstall
  ```

Tout est retiré proprement (`/Applications/AntigravityBuddy.app`, plugin `~/.gemini/config/plugins/antigravity-buddy`, cache `Application Support`, LaunchAgent et préférences).
