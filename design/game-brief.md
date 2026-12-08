# Game Brief: DEAD CITY – ÚLTIMO SOBREVIVENTE

> Registro de design do projeto. O pedido original pedia código jogável
> imediatamente. Por isso este brief reúne as decisões já tomadas, em vez de
> GDDs por sistema.

## Conceito

Sobrevivência zumbi isométrica 2.5D, para um jogador, em PC. Você é um morador
de **Santa Aurora**, uma cidade fictícia do interior, em março de 2004. O
Exército fechou as estradas e declarou "quatorze dias de quarentena". A ajuda
não vem. Não há vitória: o jogo mede quanto tempo você dura e o que descobre
sobre como tudo começou.

**Gênero:** sobrevivência sandbox, com morte permanente.
**Plataforma:** Windows, mirando a Steam.
**Motor:** Godot 4.7.2 / GDScript.
**Idiomas:** PT-BR e EN.

## Pilares

1. **Cada decisão custa algo.** Correr faz barulho, comer gasta comida que
   estraga, e lutar cansa e machuca. Não existe ação de graça.
2. **A cidade é um personagem.** O traçado é fixo, e você aprende as ruas de
   uma partida para a outra. Cada prédio tem o loot e a história que fazem
   sentido para ele.
3. **Sobreviver é aprender.** As habilidades sobem com a prática e com livros.
   O jogador também aprende: a próxima partida dura mais.
4. **Memórias, não missões.** A história está em fragmentos (bilhetes,
   rádio, fotos, documentos) espalhados pela cidade. O jogador monta o quebra-
   cabeça se quiser.

## Laço principal

```text
explorar → saquear → voltar à base → comer, dormir, curar, fabricar, construir → explorar mais longe
            ↑                                                                        │
            └──────── escassez crescente, luz e água caindo, hordas, clima ←────────┘
```

**Curto prazo (minutos):** evitar ou enfrentar zumbis, abrir contêineres,
gerenciar peso.
**Médio prazo (dias no jogo):** fome e sede, ferimentos e infecção, sono, uma
base segura.
**Longo prazo (semanas):** sem luz e sem água, agricultura, gerador, veículo,
os arcos de Memórias.

## Modos

| Modo | Para quem |
|---|---|
| **Sobrevivente** | A experiência pensada para o jogo: mortos perigosos, pouca comida, serviços caindo cedo |
| **Apocalipse** | 1,6× mais zumbis, todos rápidos, toda mordida infecta, 60% do loot, luz e água caem entre os dias 1 e 4 |
| **Construtor** | Metade dos zumbis, todos lentos, 1,6× o loot, serviços duram de 30 a 60 dias, para erguer uma base |
| **Sandbox** | Todas as opções do mundo ajustáveis |

A morte é permanente em todos os modos. A tela final mostra dias vividos,
abates, causa da morte e recorde.

## Tom e arte

- **Visual:** pixel art escura, paleta dessaturada, noites realmente escuras e
  chuva pesada. O interior das casas é vivido e bagunçado.
- **Som:** ambiente em camadas (dia, noite, chuva, vento, interior). A música é
  esparsa e a tensão sobe quando há zumbis perto.
- **Escrita:** brasileira, cotidiana, sem heróis: radialista, enfermeira,
  professora, farmacêutica, mecânico.

## Escopo da versão 0.4.0

- **Dentro:** a cidade inicial com 28 prédios no centro de um mundo de cerca
  de 16 km de lado, gerado por setores e grande o bastante para parecer sem
  fim, com 27 tipos de prédio (hospital abandonado, farmácia, padaria,
  supermercado, loja de armas e outros) e loot diferente em prédios
  repetidos. Sem terreno vazio: as sobras dos lotes e o campo recebem
  construções e objetos aleatórios. Armas para achar (lojas de armas, bases,
  esconderijos) e para fabricar. Bases militares espalhadas pelo mapa, uma
  perto da cidade. Duas zonas seguras, uma em cada ponta do mapa, com os
  melhores suprimentos. O mapa aberto não para o jogo. Chão próprio em cada
  bairro. Coleta na natureza (toras de árvores com machado, pedras com
  picareta) e uma base própria em qualquer lugar, com paredes de toras ou
  pedra, porta, janela, piso e telhado que transforma o lugar em interior.
  Todos os sistemas
  listados em [docs/game/README.md](../docs/game/README.md), 4 modos, 10
  profissões e 14 arcos de Memórias.
- **Fora:** multiplayer, mods oficiais, gamepad, andares superiores e
  integração Steam. Veja
  [docs/game/roadmap-limitations.md](../docs/game/roadmap-limitations.md).

## Onde estão os números

O balanceamento fica em `assets/data/balance.json`, lido por
`Data.bal("secao.chave", padrao)`. Os modos ficam em `assets/data/modes.json`.
Os formatos estão em [docs/game/data-schema.md](../docs/game/data-schema.md).

## Originalidade

O jogo é inspirado no gênero de sobrevivência zumbi isométrica, mas cidade,
personagens, história, arte, sons, interface e código são próprios. Nenhum
mapa, sprite, som, texto ou trecho de código de outro jogo foi usado.
