# Game Launcher para macOS

Um só app para abrir **todos** os seus jogos no Mac: apps nativos, **Steam** e jogos de Windows via **CrossOver** — cada um aberto do jeito certo (bottle certo, Steam certo, conta certa).

*Idiomas: English · Español · Português (Brasil) · 简体中文 — leia também o [README.md](README.md).*

## Recursos

- **Biblioteca única** — grade ou lista, busca, ordenação, favoritos, status (Quero jogar / Jogando / Zerado / Abandonado) e anotações.
- **Abre do jeito certo**: Steam do Mac, apps nativos e CrossOver (abre o CrossOver → o bottle → o jogo).
- **Detecção automática** de jogos Steam (Mac e dentro dos bottles) e de apps de jogos.
- **Coleções** (pastas): crie, renomeie, apague e arraste jogos para elas.
- **Capas**: arte oficial da Steam, imagens suas ou busca pelo nome.
- **Horas e estatísticas** por jogo, semana e plataforma.
- **Capturas de tela** com `\` ou `=` (ou o botão home/share do controle) durante o jogo, em `~/Desktop/Prints My Launcher/<jogo>/`, com galeria filtrável por jogo.
- **Backup de saves** em `.zip` com um clique.
- **Controles**: Xbox, **PlayStation DualShock 4 / DualSense** e Switch Pro — navegue pelo app inteiro e use o modo tela cheia.
- **Busca rápida** com `⌃⌥ Espaço` e ícone na barra de menus.
- **Contador de FPS** (Metal HUD da Apple) ao abrir o jogo.

## Instalação

1. Baixe o `.dmg` na página de [Releases](../../releases).
2. Arraste **Game Launcher** para **Aplicativos**.
3. O app não é notarizado (sem Developer ID pago), então na primeira vez: **botão direito → Abrir → Abrir**. Se aparecer "danificado": `xattr -dr com.apple.quarantine "/Applications/Game Launcher.app"`

Requer **macOS 14 Sonoma ou superior** (Apple Silicon e Intel).

## Privacidade

Sem telemetria, sem contas, tudo fica no seu Mac (`~/Library/Application Support/GameLauncher/`). A única rede usada é para baixar capas da loja pública da Steam; elas ficam em cache local e **não** vêm dentro do app.

## Compilar

```bash
./build.sh        # gera "Game Launcher.app"
./make_dmg.sh     # gera dist/GameLauncher-<versão>.dmg
```

## Sobre o projeto

Este app foi **criado com ajuda de IA (Claude, da Anthropic)**, com direção e testes do mantenedor numa biblioteca pessoal de jogos. É software livre (MIT), **sem garantias**: podem existir bugs, então reporte nas Issues. Contribuições são bem-vindas.

## Licença

[MIT](LICENSE). Projeto sem vínculo com Valve, CodeWeavers, Microsoft, Sony, Nintendo ou Apple; as marcas pertencem aos seus donos.
