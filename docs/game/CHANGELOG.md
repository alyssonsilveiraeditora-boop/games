# Changelog: DEAD CITY – ÚLTIMO SOBREVIVENTE

Versão no formato `MAIOR.MENOR.CORREÇÃO`. A versão do jogo fica em
`project.godot` (`config/version`) e em `export_presets.cfg`.

## [0.1.0] - 2026-12-07

Primeira versão jogável.

### Adicionado

- **Cidade e exploração**
  - Santa Aurora, 192×192 tiles, com 28 prédios: casas, supermercado,
    farmácia, clínica, delegacia, escola, oficina, posto, restaurante,
    armazéns, apartamentos e celeiro.
  - Fazenda, mata, rio e lago.
  - Paredes e telhados ficam transparentes quando o jogador está atrás ou
    dentro do prédio.
- **Zumbis**
  - Cerca de 520 por partida.
  - Usam visão e audição, andam em hordas e migram.
  - Batem em portas, alguns rastejam, e a velocidade depende do modo.
- **Combate**: corpo a corpo e armas de fogo, munição, recarga, ruído,
  empurrão, esquiva e coquetel molotov.
- **Inventário**: arrastar e soltar, peso, contêineres, durabilidade, hotbar,
  roupas e mochila, e itens no chão. O loot muda conforme o tipo do prédio e
  fica mais escasso com o tempo.
- **Sobrevivência**
  - Fome, sede, cansaço, sono, tédio, estresse, temperatura e molhado.
  - A comida estraga.
  - Luz e água caem nas primeiras semanas.
- **Saúde**: dano por parte do corpo, seis tipos de ferimento, infecção e
  tratamentos.
- **Atividades**
  - Construção (16 peças), crafting (68 receitas), agricultura, pesca e
    cozinha.
  - Gerador, coleta de chuva e armadilhas.
- **Veículos**: combustível, bateria, pneus, chave, ligação direta, buzina,
  faróis e barulho.
- **Fogo**: espalha por madeira, é apagado por chuva e água, e deixa cinzas.
  Também aparece como evento aleatório.
- **Personagem**: 10 profissões e 48 traços. As habilidades sobem com a prática
  e com livros.
- **Ambiente e eventos**
  - Calendário com estações (hemisfério sul), clima, e ciclo dia/noite.
  - Eventos aleatórios: alarmes, tiros, gritos, helicóptero, incêndios e
    hordas.
- **Modos**: Sobrevivente, Apocalipse, Construtor e Sandbox. Morte permanente
  e recordes.
- **Memórias da Cidade**: arcos 1–3, com 16 fragmentos e recompensas por arco
  completo.
- **Menus**: principal, novo jogo, criação de personagem, configurações
  (vídeo, áudio, controles, idioma), carregar, conquistas, créditos, pausa e
  tela de morte.
- **Plataforma**: 17 conquistas locais, saves locais com backup e idiomas PT-BR
  e EN.
- **Export**: preset Windows x86_64 com ícone e script de build.
- **Testes**: verificação de sintaxe, 51 testes unitários e 28 verificações de
  integração.

### Corrigido durante o desenvolvimento

- Carregar um save deixava o mapa vazio, porque o resultado de
  `WorldData.from_dict` era descartado.
- Fogueiras acesas não iluminavam.
- Fragmentos de memória marcados como "escritório" nunca apareciam. Agora
  mesas e arquivos contam como escritório. Há um teste de regressão.

### Conhecido

Veja [roadmap-limitations.md](roadmap-limitations.md). Os principais pontos:

- Os textos dentro do jogo e os arcos 4–14 aguardam aprovação.
- O `.exe` não foi executado no Windows.
- A Steam não está integrada.
