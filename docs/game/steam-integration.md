# Integração com a Steam: estado real

**Resumo: a Steam NÃO está integrada.** Nada aqui foi testado com o Steamworks.
O código tem um ponto de entrada preparado, mais nada.

## O que existe

| Item | Estado | Onde |
|---|---|---|
| API única de plataforma (`Platform.unlock`, `Platform.add_stat`, `Platform.set_stat_max`) | **Feito e testado** com o backend LOCAL | `src/autoload/platform.gd` |
| Conquistas locais: 17, com nomes e descrições PT/EN | **Feito.** Ficam em `user://platform.json` e aparecem no menu Conquistas | `assets/data/achievements.json` |
| Estatísticas: abates, dias, itens fabricados, construções, memórias | **Feito**, no backend LOCAL | `platform.gd` e chamadas nos sistemas |
| Backend STEAM | **Esboço, nunca executado.** Só liga se existir um singleton `Steam` no motor | `platform.gd` (`_steam_init`, `unlock`, `add_stat`) |
| Pasta de saves | Local (`user://saves/`), em um só lugar, para um futuro Steam Cloud | `SaveManager` |

## O que o backend STEAM faz hoje

- Em `_ready()`, procura um singleton chamado `Steam`, como o que o
  GDExtension **GodotSteam** registra.
- Se o singleton existir:
  - chama `steamInitEx(false)`;
  - roda `run_callbacks()` a cada frame;
  - repassa `setAchievement`/`storeStats` e `setStatInt` quando uma conquista
    ou estatística muda.
- Os nomes dos métodos seguem a API do GodotSteam, mas **não foram conferidos
  com uma versão instalada**. Cada chamada verifica `has_method` antes. Então,
  se a API for diferente, o jogo não quebra, mas a Steam também não recebe
  nada.

## O que falta para integrar de verdade

1. **Conta Steamworks e App ID.** Exige a taxa do Steam Direct.
2. **Instalar o GodotSteam** como GDExtension compatível com o Godot 4.7.x, em
   `addons/`. Não está no repositório.
3. **Criar as 17 conquistas e as estatísticas** no painel do Steamworks, com os
   mesmos IDs de `assets/data/achievements.json`.
4. **Conferir as chamadas** de `platform.gd` com a versão instalada do
   GodotSteam e testar com o cliente Steam aberto:
   - abrir o jogo sem a Steam;
   - abrir pela Steam;
   - desbloquear uma conquista;
   - ver as estatísticas no painel.
5. **Steam Cloud:** configurar o Auto-Cloud apontando para
   `%APPDATA%\DeadCity\saves\`, ou implementar a Cloud API. Nada disso existe
   hoje.
6. **Overlay, Rich Presence e workshop de mods:** não implementados.
7. **Depots e build:** subir o `.exe` com o SteamPipe (ContentBuilder). Não
   existe script para isso.
8. **Página da loja:** capsules, trailer, descrições e classificação etária.
   Nada foi preparado.

Até esses passos serem feitos **e testados**, o jogo deve ser tratado como
**sem integração Steam**.
