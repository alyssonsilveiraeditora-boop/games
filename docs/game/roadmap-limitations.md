# Limitações conhecidas e próximos passos (v0.4.0)

Lista honesta do que **não** está pronto, do que foi feito de forma
simplificada e do que não pôde ser testado.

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
  - Não é infinito de verdade: são 16 384×16 384 tiles (cerca de 16 km de
    lado), com litoral na borda. Do centro até o mar são uns 35 minutos
    correndo em linha reta.
  - O save cresce com a exploração: cerca de 8 KB por setor visitado. Visitar
    mil setores dá uns 8 MB.
  - Todos os setores visitados ficam na memória, comprimidos, enquanto a
    partida está aberta. Não são gravados em disco aos poucos.
  - A simulação acontece só nos setores carregados (3×3 em volta do jogador,
    até 20). Longe dele, zumbis e plantações ficam parados; as plantações
    recuperam o tempo quando o setor volta.
  - Ainda não há shopping.
  - Os prédios novos reaproveitam os móveis e sprites existentes: não há arte
    nova para eles. A loja de armas, os prédios militares e os abrigos usam
    as mesmas paredes e móveis dos outros prédios.
  - **Saves da 0.3.0:** abrem na 0.4.0 (testado com um save real da 0.3.0).
    Os pisos novos e os pedregulhos só aparecem nas áreas ainda não
    visitadas, e paredes construídas antes da 0.4.0 não podem ser
    desmontadas.
  - **Saves da 0.2.0:** abrem na 0.3.0, mas o que você já explorou fica como
    estava. As novidades (terrenos preenchidos, bases, lojas de armas)
    aparecem só nas áreas ainda não visitadas. Se você já passou pelo local da
    base perto da cidade, ela não aparece nesse save, mas o mapa ainda marca o
    lugar. Num jogo novo está tudo lá.
  - As zonas seguras não têm sobreviventes nem comércio: os "melhores itens"
    estão nos contêineres, e o portão e os muros são a proteção. Zumbis que
    vêm de fora podem entrar se o portão ficar aberto.
  - Os veículos militares usam os mesmos modelos de picape e van, pintados de
    verde-oliva, com a mesma dirigibilidade dos outros carros.
  - Atravessar setores muito rápido de carro ainda dá travadas curtas (pior
    quadro de cerca de 48 ms num servidor sem placa de vídeo). Não foi medido
    em PC real.
- **Sobreviventes (NPCs):**
  - Ficam parados no lugar deles. Viram para você quando você chega perto,
    mas não andam, não dormem e não seguem rotina.
  - Zumbis ignoram os sobreviventes, e eles não podem ser feridos nem
    atacados. Também não ajudam a defender a zona.
  - Cada papel tem uma fala só, sempre a mesma. Não há diálogo com escolhas.
  - Não há troco: se você der mais pontos do que precisa, perde a diferença.
    A janela avisa quando isso acontece.
  - Missões de visita contam ao entrar em qualquer prédio do tipo pedido,
    mesmo que você já tenha estado lá antes.
- **Andares e porões:**
  - Os zumbis não sobem nem descem escadas. Cada andar tem os seus zumbis,
    sorteados na primeira vez que você sobe, e nenhum fica a menos de 5
    tiles da escada.
  - Barulho, fogo e luz não passam de um andar para outro. Um tiro no 3º
    andar não atrai os zumbis da rua.
  - De um andar de cima não dá para ver a rua: em volta do prédio fica
    escuro.
  - O espaço da escada é aberto à força na planta. Às vezes ele corta um
    cômodo e deixa um pedaço de parede ou uma porta sem sentido.
  - Prédios gerados antes desta versão (saves antigos) não ganham andares.
  - Não há janelas de onde pular, telhados para andar, nem elevador.
  - Visto da rua, um prédio de 6 andares é desenhado com no máximo 4
    andares acima do térreo, para não cobrir a tela.
  - Os prédios novos (edifício comercial e residencial) usam as paredes e
    os móveis que já existiam: não há arte nova para eles.
- **Base própria:**
  - Zumbis não quebram paredes, nem as suas. Eles atacam só portas, janelas
    e cercas, então uma base sem porta nem janela fica fechada para eles.
  - A janela construída usa lona, porque não há item de vidro.
  - O telhado é sempre plano (um quadrado por peça), e só há dois tipos:
    tábuas e zinco.
  - O mapa (M) não marca a sua base.
  - Um objeto encostado numa parede pode ser usado do lado de fora, porque o
    alcance de interação não considera paredes. Isso vale para casas da
    cidade também.
  - Paredes, portas e janelas construídas antes da 0.4.0 continuam de pé,
    mas não aparecem como "construídas por você" e não podem ser
    desmontadas.
- **Coleta:** árvores derrubadas e pedras quebradas não voltam. Pedregulhos e
  a pedreira aparecem só em áreas geradas a partir da 0.4.0.
- **Inventário:** as transferências entre contêineres são instantâneas. Comer,
  ler, tratar ferimentos e construir levam tempo.
- **Arte e som:**
  - São gerados por scripts (`tools/asset-pipeline/`).
  - Servem para jogar e são originais, mas ainda não são arte final feita à
    mão por um artista.
  - Os sons são sintetizados.
- **Acessibilidade:**
  - O controle de Xbox e PlayStation e o modo para daltônicos existem desde
    a versão 0.5, mas o controle **não foi testado com um controle de
    verdade**. Só foi testado com eventos de controle simulados dentro do
    Godot.
  - Os botões do controle não podem ser trocados.
  - Não há navegação por foco nos menus (o controle move o cursor).
  - O modo para daltônicos é um filtro sobre a tela. Não foi avaliado por
    pessoas daltônicas.
- **Testes:**
  - O gdUnit4 não está instalado. Há um executor próprio em `tests/`.
  - O comando de CI descrito em `CLAUDE.md` (gdUnit4) não funciona como está.
- **Ajustes de texto apontados pela tradução:**
  - `msg_place_hint` e `win_build_help` citam o nome das ações em vez da tecla
    configurada.
  - "Vazio" é masculino mesmo depois de nomes de itens femininos.

## Próximos passos sugeridos

1. Rodar o `.exe` em Windows 10 e 11, numa máquina modesta, e medir FPS.
2. Testar o controle com um controle de Xbox e um de PlayStation de verdade,
   no Windows.
3. Capturas de tela de todas as janelas em 1280×720 e 1920×1080, com escala de
   interface de 100% e de 150%.
4. Integração Steam real, seguindo o roteiro em
   [steam-integration.md](steam-integration.md).
5. Arte e som finais, substituindo os gerados por script e mantendo os mesmos
   formatos (veja [asset-contract.md](asset-contract.md)).
6. Zumbis que seguem você pela escada e barulho que passa entre andares;
   shopping; arte própria para os prédios novos.
7. Gravar setores frios em disco aos poucos, para saves de partidas muito
   longas.
8. Sobreviventes: andar pela zona, conversar com falas variadas e se
   defender se um zumbi entrar.
9. Base própria: vidro para janelas, mais tipos de telhado, marcador no
   mapa, e zumbis que forçam paredes fracas.
