# Controles

Os valores padrão estão em `Settings.DEFAULT_BINDINGS`, em
`src/autoload/settings.gd`. Quase todos podem ser remapeados em
**Configurações → Controles**. Os remapeamentos ficam em
`user://settings.cfg`.

## Movimento e ação

| Ação | Tecla padrão | Observação |
|---|---|---|
| Andar | W A S D | |
| Correr | Shift (segurar) | Gasta fôlego e faz barulho |
| Agachar / furtividade | Ctrl | Mais lento e silencioso; os zumbis veem e ouvem menos |
| Interagir | E | Age sobre o que está sob o cursor; abre um menu quando há mais de uma opção |
| Atacar | Botão esquerdo do mouse | Na direção do cursor. Armas brancas atacam enquanto o botão fica pressionado; armas de fogo dão um tiro por clique, menos a submetralhadora e o fuzil de assalto, que disparam em sequência enquanto o botão fica pressionado |
| Mirar | Botão direito do mouse (segurar) | Mostra o cone de mira das armas de fogo |
| Empurrar | Espaço | Empurra zumbis e dá tempo para fugir |
| Esquivar | Q | |
| Recarregar | R | Também gira a peça no modo de construção |
| Lanterna | F | Precisa de lanterna com pilha |
| Zoom | Roda do mouse, ou `=` e `-` | |
| Hotbar | 1 a 9 | Usa ou empunha o item do slot |

## Janelas

| Janela | Tecla padrão |
|---|---|
| Inventário | I ou Tab |
| Saúde | H |
| Mapa | M |
| Construção | C |
| Crafting | B |
| Habilidades | K |
| Diário (Memórias e estatísticas) | J |
| Catálogo de itens | L |
| Pausa / fechar janela | Esc |

## Atalhos fixos

| Ação | Tecla |
|---|---|
| Salvamento rápido | F5 |
| Captura de tela | F12 |

## Inventário

- **Arrastar e soltar** move itens entre o inventário, a mochila, os slots de
  equipamento, os contêineres e o chão.
- **Ctrl ou Shift ao soltar** move uma unidade só de uma pilha.
- **Botão direito em um item** abre as ações: comer, beber, usar, ler,
  vestir, equipar, separar, largar, ver no catálogo e outras.

## Catálogo (L)

- Digite na busca para filtrar por nome; Enter abre o primeiro resultado.
  Enquanto você digita, o personagem não anda.
- Clique num ingrediente, numa ferramenta ou num uso para abrir a página
  dele. "Voltar" refaz o caminho.
- "Fixar na tela" mostra a receita abaixo do relógio, com o que falta.
  Clique no painel para abrir o catálogo; o botão direito solta o objetivo.

## Mapa (M)

| Ação | Botão |
|---|---|
| Zoom | Roda do mouse |
| Mover o mapa | Arrastar com o botão esquerdo |
| Centralizar em você | Botão direito ou clique duplo |

O mapa acompanha você enquanto anda com ele aberto. Ao arrastar, ele para de
acompanhar; o botão direito volta a centralizar e a acompanhar. As duas zonas
seguras sempre aparecem (com seta e distância quando estão fora da tela), e
as bases militares aparecem depois que você passa por elas. A base perto da
cidade inicial já vem marcada.

## Modo de construção

| Ação | Botão |
|---|---|
| Posicionar | Botão esquerdo |
| Cancelar | Botão direito |
| Girar | R |

## Coleta na natureza

Pare perto de uma árvore, pedra, pedregulho, toco ou arbusto e aperte **E**.
O menu mostra o que dá para fazer com o que você carrega:

| Alvo | Opção | Precisa de |
|---|---|---|
| Árvore | Derrubar (toras e galhos) | Um machado: machado, machado de bombeiro, machadinha ou machado de pedra |
| Árvore ou arbusto | Quebrar galhos | Nada (uma vez por dia em cada um) |
| Toco | Cortar em lenha | Um machado |
| Pedra | Quebrar com a picareta, ou catar pedras | Picareta para quebrar; nada para catar |
| Pedregulho | Quebrar com a picareta | Picareta: picareta, picareta de pedra ou machado de bombeiro |

O trabalho corre sozinho e acelera o relógio enquanto dura. Para interromper,
ande.

## Base própria

- Escolha uma peça na janela de **Construção (C)**, clique em
  **Posicionar** e clique no lugar. Paredes, portas e janelas ficam no lado
  do quadrado mais perto do cursor.
- Um **telhado** cobre um quadrado. Ele precisa encostar numa parede, porta,
  janela ou cerca, ou num telhado seu a até 3 quadrados de uma parede. Se não
  der, a mensagem diz isso.
- **Desmontar:** com martelo ou pé de cabra, aperte **E** numa parede,
  porta, janela ou telhado que você construiu e escolha **Desmontar**. Metade
  do material volta para o chão.

## Dentro de um veículo

| Ação | Tecla |
|---|---|
| Ligar o motor | R ou W (com chave, ou ligação direta) |
| Dirigir | W A S D |
| Buzina | Espaço |
| Faróis | F |
| Sair do veículo | E |

## Limitações

Ainda não há suporte a **gamepad**. Veja
[roadmap-limitations.md](roadmap-limitations.md).
