# Limitações conhecidas e próximos passos (v0.1.0)

Lista honesta do que **não** está pronto, do que foi feito de forma
simplificada e do que não pôde ser testado.

## Bloqueios que dependem de aprovação

| Item | Situação | Para resolver |
|---|---|---|
| **Textos do jogo (HUD, janelas, menus de contexto, tutorial, mensagens)** | A tabela `strings_game.json`, com 556 chaves em PT-BR e EN, está pronta e validada em `production/drafts/`. **Ainda não está instalada no jogo.** Sem ela, a interface **dentro** do jogo mostra as chaves cruas (`act_eat`, `win_inventory`…). Os menus principais já estão traduzidos (`strings_menu.json`). | Aprovar a cópia para `assets/i18n/strings_game.json` |
| **Memórias da Cidade, arcos 4–14** | Estão escritos: 11 arcos, 55 fragmentos, PT e EN, em `production/drafts/memories_arcs_04-14.json`. **O jogo tem só os arcos 1–3** (16 fragmentos). | Aprovar a junção em `assets/data/memories.json` |

## Não testado

- **O `.exe` do Windows nunca foi executado.** Ele foi exportado, e o pacote de
  dados roda no Godot do Linux. Mas não houve teste em Windows: sem Windows e
  sem Wine no ambiente de desenvolvimento.
- **Desempenho (60 FPS em PC de entrada) não foi medido** em hardware real. O
  renderizador de compatibilidade (OpenGL 3.3) e a renderização por setor
  foram escolhidos para isso, mas não há número medido.
- **Escala de interface de 150% e resolução mínima** não foram conferidas com
  capturas de tela.
- **Tela cheia e troca de resolução** existem nas configurações, mas não foram
  testadas em monitores reais.

## Steam

**Não integrada.** Veja [steam-integration.md](steam-integration.md).

## Simplificações em relação ao pedido original

- **Iluminação:**
  - Não há sombras dinâmicas.
  - A luz é uma camada de escuridão com shader. Ela inclui o cone de visão do
    jogador, a luz de lâmpadas, fogueiras, fogo e lanterna, e a variação de
    dia e noite.
  - Paredes não projetam sombras.
- **Mundo:**
  - É um único mapa de 192×192 m, a cidade de Santa Aurora, com 28 prédios e
    sem andares superiores.
  - A **renderização** é por setor (pedaços de 16×16). A **simulação e o save
    são do mundo inteiro**: não há carregamento de setor do disco, nem mapas
    maiores.
  - Faltam tipos de prédio como igreja, shopping, bombeiros e hospital grande.
    A clínica faz o papel de hospital.
  - A casa inicial fica a 6 tiles da borda oeste do mapa. Além da cerca, a
    tela mostra preto, que é a área fora do mapa. Falta uma borda visual, como
    mata densa.
- **Inventário:** as transferências entre contêineres são instantâneas. Comer,
  ler, tratar ferimentos e construir levam tempo.
- **Arte e som:**
  - São gerados por scripts (`tools/asset-pipeline/`).
  - Servem para jogar e são originais, mas ainda não são arte final feita à
    mão por um artista.
  - Os sons são sintetizados.
- **Acessibilidade:** **sem gamepad** e **sem modo para daltônicos**. As regras
  do próprio projeto pedem os dois.
- **Testes:**
  - O gdUnit4 não está instalado. Há um executor próprio em `tests/`.
  - O comando de CI descrito em `CLAUDE.md` (gdUnit4) não funciona como está.
- **Ajustes de texto apontados pela tradução:**
  - `msg_place_hint` e `win_build_help` citam o nome das ações em vez da tecla
    configurada.
  - "Vazio" é masculino mesmo depois de nomes de itens femininos.

## Próximos passos sugeridos

1. Instalar a tabela de textos e os arcos 4–14, se aprovados.
2. Rodar o `.exe` em Windows 10 e 11, numa máquina modesta, e medir FPS.
3. Gamepad e modo para daltônicos.
4. Capturas de tela de todas as janelas em 1280×720 e 1920×1080, com escala de
   interface de 100% e de 150%.
5. Integração Steam real, seguindo o roteiro em
   [steam-integration.md](steam-integration.md).
6. Arte e som finais, substituindo os gerados por script e mantendo os mesmos
   formatos (veja [asset-contract.md](asset-contract.md)).
7. Andares superiores e porões; mais tipos de prédio; um segundo bairro.
8. Carregamento de setor do disco, se o mapa crescer além de cerca de 256×256.
