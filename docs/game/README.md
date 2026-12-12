# DEAD CITY – ÚLTIMO SOBREVIVENTE

Jogo de sobrevivência zumbi isométrico 2.5D para PC (Windows), feito em
**Godot 4.7.2 + GDScript**. Você é um sobrevivente em Santa Aurora, uma cidade
fictícia em quarentena, em março de 2004. Não há como vencer, só durar mais.

Versão atual: **0.8.0** (versão jogável de desenvolvimento, não é release
comercial).

## Como rodar

1. Instale o Godot **4.7.2** (versão padrão, não a .NET).
2. Abra `project.godot` na raiz do repositório.
3. Aperte **F5**. A cena inicial é `src/scenes/boot.tscn`.

Pela linha de comando:

```bash
godot --path .
```

Para gerar o `.exe` do Windows, veja [build.md](build.md).

## O que está jogável

- **Mapa e exploração:** o mundo tem 16 384×16 384 tiles (cerca de 16 km de
  lado). A cidade inicial, Santa Aurora, fica no centro, e o resto é gerado
  por setores conforme você anda: centros, subúrbios, distritos industriais,
  hospitais, fazendas, matas, lagos e, na borda, o litoral. O mapa (tecla M)
  acompanha você enquanto anda.
- **Bairros brasileiros e praias (0.9):** em algumas regiões do mapa (34 a 46
  bairros, menos de 1% da área) há favela com becos e lajes, metrô de
  superfície, rua de padarias e botecos, feira livre e a rua do bloco de
  carnaval, com o trio elétrico e a horda fantasiada. Nos dois litorais, a
  Praia da Aurora e a Praia do Farol têm calçadão, coqueiros e quiosques. Lá
  aparecem carros populares, peruas e motos, comida brasileira, orelhões que
  tocam, pichações e músicas próprias. O primeiro bairro, o Morro da Aurora,
  fica logo ao sul da cidade inicial.
- **Gráficos em alta resolução (0.6.0):** cenário, personagens, armas e
  efeitos desenhados com o dobro de detalhe e mostrados com filtro suave.
  Dentro de casa, as paredes da frente viram um rodapé baixo; atrás de
  móveis altos, árvores e prédios, um círculo suave em volta do personagem
  fica transparente.
- **Personagem e roupas (0.7–0.8):** sexo masculino ou feminino, cabelos,
  barbas, roupas, acessórios e a cor do calçado na criação. Lojas de roupas
  abandonadas pelo mapa com as peças desenhadas.
- **Corpo com ferimentos na tela (0.8):** no canto inferior direito, mostra
  cada ferimento e onde está cada atadura, curativo, ponto ou tala.
- **Janelas como no PC (0.8):** arraste o título para mover, as bordas ou o
  canto para mudar o tamanho; o jogo lembra onde ficou. Clique duplo no
  título volta ao padrão.
- **Movimento:** o personagem acelera e freia aos poucos, vira o corpo para
  a nova direção e tem animações de respirar parado, andar, correr e andar
  agachado, tocadas no ritmo dos pés. A câmera olha um pouco à frente.
- **Chão de cada bairro:** centro, subúrbio, distrito industrial, hospital,
  base militar, zona segura e campo têm calçadas, praças, quintais e
  gramados próprios (53 pisos novos na 0.4.0), sorteados por setor e lote.
- **Terrenos preenchidos:** em volta dos prédios há lojas e casas extras,
  estacionamentos, praças, obras, feiras, acampamentos, barreiras militares,
  ruínas, ferros-velhos e esconderijos de armas. No campo aparecem
  acampamentos, carros batidos, cargas lançadas, torres de caça e postos.
- **Bases militares:** cercadas, com torres de vigia, alojamentos, posto de
  comando, arsenal trancado, veículos militares e zumbis de farda. Uma fica
  sempre a uns 500 m da cidade inicial; as outras se espalham pelo mapa.
- **Duas zonas seguras,** uma em cada ponta do mapa, no fim da rodovia
  principal: muradas, com portão, os melhores suprimentos do jogo, veículos
  abastecidos com a chave na ignição, horta e poço. Nenhum zumbi nasce lá
  dentro. O mapa sempre mostra as duas, com a distância.
- **Prédios:** 30 tipos. São casas, apartamentos, supermercado, farmácia,
  padaria, restaurante, bar, loja de roupas, loja de ferragens, loja de
  armas, posto, oficina, galpão, celeiro, escola, igreja, escritórios, motel,
  delegacia, bombeiros, clínica, hospital abandonado, alojamento militar,
  posto de comando, arsenal militar, abrigo e depósito de suprimentos, e,
  nos bairros brasileiros, casa de favela, padaria de bairro e boteco.
  Prédios repetidos têm loot diferente.
- **Interiores:** paredes ficam transparentes quando o jogador está atrás delas
  e o telhado some quando você entra.
- **Zumbis:**
  - Criados por setor quando ele carrega, mais nas cidades e nos hospitais.
  - Usam visão e audição, andam em hordas e migram.
  - Batem em portas, alguns rastejam, e a velocidade depende do modo.
- **Combate:**
  - Corpo a corpo e armas de fogo, com munição, recarga e ruído.
  - Submetralhadora e fuzil de assalto automáticos (segure o botão), besta
    silenciosa, espingarda de cano e taco com pregos. As armas aparecem em
    lojas de armas, bases, zonas seguras e esconderijos; as improvisadas
    também podem ser fabricadas.
  - Empurrão, esquiva e coquetel molotov.
- **Inventário:**
  - Arrastar e soltar, com peso e contêineres.
  - Durabilidade, hotbar de 9 slots, roupas e mochila.
  - Itens no chão. O loot muda conforme o tipo do prédio.
- **Sobrevivência:**
  - Fome, sede, cansaço, sono, tédio, estresse, temperatura e molhado.
  - A comida estraga.
  - Luz e água caem nas primeiras semanas.
- **Saúde:** dano por parte do corpo. Os ferimentos são arranhão, laceração,
  mordida, corte de vidro, queimadura e fratura. Há infecção, curativos,
  desinfetante, tala e remédios.
- **Coleta na natureza:** derrubar árvores com machado (toras, galhos e
  toco para lenha), quebrar pedras e pedregulhos com picareta ou catar
  pedras com a mão, e quebrar galhos de árvores e arbustos. Arbustos também
  podem ser revistados atrás de frutinhas, cogumelos, ervas e minhocas. No
  campo e na mata há pedreiras abandonadas com ferramentas.
- **Catálogo de itens (L):** todos os itens desde o início, com busca,
  como conseguir cada um (receitas, coleta e onde ele aparece) e para que
  serve. Uma receita pode ser fixada na tela, mostrando o que falta juntar.
- **Base própria:** em qualquer lugar, com paredes de tábuas, toras ou
  pedra, portas, porta reforçada, janelas, piso de tábuas ou de pedra e
  telhado de tábuas ou de zinco. Debaixo do seu telhado é dentro de casa
  (seco, temperatura amena, menos ansiedade), e nenhum zumbi nasce lá
  dentro. O que você construiu pode ser desmontado e devolve metade do
  material.
- **Atividades:** construção (23 peças), crafting (87 receitas),
  agricultura, pesca, cozinha, gerador, coleta de chuva e armadilhas.
- **Veículos:** combustível, bateria, pneus, chave, ligação direta e barulho.
  A direção padrão leva o carro para onde você aponta; a clássica (W acelera,
  A e D viram) fica em Configurações → Controles. As teclas de andar e de
  dirigir vão reto pela tela: W sobe, S desce, A vai para a esquerda e D para
  a direita (o modo "seguindo as ruas" fica em Configurações → Controles).
- **Fogo:** espalha por paredes de madeira e de toras, é apagado por chuva
  e água, e deixa cinzas.
- **Personagem:** 10 profissões e 48 traços. As habilidades sobem com a
  prática e com livros.
- **Criação do personagem:** corpo masculino ou feminino, 8 tons de pele,
  38 cabelos, 18 barbas e 12 cores de cabelo. São 50 roupas (camisas,
  casacos, calças, shorts, calçados e luvas) com várias cores cada, 38
  acessórios (bonés, chapéus, capacetes, óculos, máscaras, cachecóis,
  coletes, cinto, brincos, correntes) e 6 detalhes no braço (tatuagens,
  emblema, braçadeira, munhequeira, pulseira). A aba Estilos traz 10
  combinações prontas e o uniforme de cada profissão, para os dois corpos.
  As roupas escolhidas viram as roupas iniciais; os acessórios são só
  visuais.
- **Ambiente e eventos:**
  - Calendário, estações, clima (chuva, tempestade, neblina) e ciclo dia/noite.
  - Eventos aleatórios: alarmes, incêndios, hordas e helicóptero.
- **Modos:** Sobrevivente, Apocalipse, Construtor e Sandbox. No Novo Jogo
  você escolhe a regra de morte: morte permanente (a tela final mostra as
  estatísticas e o recorde) ou renascer na última cama em que dormiu,
  mantendo os itens, deixando-os onde morreu (uma caveira no mapa) ou
  perdendo tudo.
- **Modo História "Quatorze Dias":** prólogo e sete capítulos num mapa
  próprio (o Vale do Turvo), com personagens, falas, escolhas e dois finais
  decididos pelas suas ações. Abre pelo menu principal (Modo História), que
  lista os capítulos e deixa jogar de novo os já terminados. O roteiro e as regras estão em
  `design/narrative/modo-historia.md`.
- **Lore:** "Memórias da Cidade" são fragmentos de história escondidos nos
  contêineres. São 14 arcos, com 71 fragmentos.
- **Interface e opções:**
  - Menus, configurações (vídeo, áudio, controles remapeáveis, idioma) e
    tutorial.
  - Controle de Xbox e PlayStation (testado com eventos simulados, ainda não
    com um controle de verdade) e modo para daltônicos.
  - Conquistas locais, créditos e idiomas PT-BR e EN.

O que **não** está pronto ou não foi testado está listado em
[roadmap-limitations.md](roadmap-limitations.md). Leia antes de considerar
qualquer item acima "pronto para a Steam".

## Documentos

| Documento | Conteúdo |
|---|---|
| [controls.md](controls.md) | Controles padrão |
| [architecture.md](architecture.md) | Estrutura do código e dos dados |
| [build.md](build.md) | Testes, export Windows e verificação |
| [steam-integration.md](steam-integration.md) | Estado real da integração Steam |
| [roadmap-limitations.md](roadmap-limitations.md) | Limitações conhecidas e próximos passos |
| [CHANGELOG.md](CHANGELOG.md) | Histórico de versões do jogo |
| [data-schema.md](data-schema.md) | Formato dos arquivos JSON de dados |
| [asset-contract.md](asset-contract.md) | Formato dos sprites e atlas |
| [../../design/game-brief.md](../../design/game-brief.md) | Visão do jogo |

## Originalidade

O jogo é inspirado no gênero de sobrevivência zumbi isométrica. Mapa,
personagens, sprites, sons, código, interface e história foram criados para
este projeto. Os sprites e sons são gerados por scripts em
`tools/asset-pipeline/`. Não há conteúdo copiado de outro jogo.
