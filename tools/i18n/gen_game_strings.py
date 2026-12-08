# Builds the draft of assets/i18n/strings_game.json (pt_BR primary, en secondary).
# Output goes to the scratchpad; installing it in the repo needs user approval.
import json, sys
from collections import OrderedDict

OUT = sys.argv[1]
S = OrderedDict()
FAM = OrderedDict()


def add(fam, key, pt, en):
    assert key not in S, key
    S[key] = {"en": en, "pt_BR": pt}
    FAM[fam] = FAM.get(fam, 0) + 1


S["_doc"] = {
    "en": "In-game strings (HUD, log messages, actions, context menus, windows, dynamic families prop_/part_/wound_/status_/tag_...). Placeholders are String.format positional {0}, {1}. Owner: localization-lead.",
    "pt_BR": "Textos do jogo (HUD, mensagens, ações, menus de contexto, janelas e famílias dinâmicas). Marcadores posicionais {0}, {1}. Responsável: localization-lead.",
}

# ---------------------------------------------------------------- actions
A = [
    ("act_add_fuel", "Alimentar o fogo", "Add fuel"),
    ("act_barricade", "Fazer barricada", "Barricade"),
    ("act_change_tire", "Trocar pneu", "Change tire"),
    ("act_clear_dead_crop", "Limpar planta morta", "Clear dead crop"),
    ("act_clear_glass", "Tirar cacos de vidro", "Clear broken glass"),
    ("act_climb_fence", "Pular cerca", "Climb fence"),
    ("act_climb_window", "Pular janela", "Climb through window"),
    ("act_close_door", "Fechar porta", "Close door"),
    ("act_close_window", "Fechar janela", "Close window"),
    ("act_cook", "Cozinhar", "Cook"),
    ("act_craft", "Fabricar", "Craft"),
    ("act_dismantle", "Desmontar", "Dismantle"),
    ("act_drink", "Beber", "Drink"),
    ("act_drink_from", "Beber água ({0})", "Drink water ({0})"),
    ("act_eat", "Comer: {0}", "Eat: {0}"),
    ("act_enter_vehicle", "Entrar: {0}", "Get in: {0}"),
    ("act_fill_containers", "Encher recipientes", "Fill containers"),
    ("act_fill_fuel", "Encher galão", "Fill fuel can"),
    ("act_generator_off", "Desligar gerador", "Turn generator off"),
    ("act_generator_on", "Ligar gerador", "Turn generator on"),
    ("act_glovebox", "Abrir porta-luvas", "Open glovebox"),
    ("act_harvest", "Colher", "Harvest"),
    ("act_hotwire", "Fazer ligação direta", "Hotwire"),
    ("act_inspect", "Examinar", "Inspect"),
    ("act_inspect_crop", "Examinar planta", "Inspect crop"),
    ("act_inspect_vehicle", "Examinar veículo", "Inspect vehicle"),
    ("act_install_battery", "Instalar bateria", "Install battery"),
    ("act_kick_door", "Chutar porta", "Kick door"),
    ("act_light_fire", "Acender fogueira", "Light fire"),
    ("act_listen_radio", "Ouvir rádio", "Listen to radio"),
    ("act_loot_ground", "Ver o chão", "Check the ground"),
    ("act_open_door", "Abrir porta", "Open door"),
    ("act_open_window", "Abrir janela", "Open window"),
    ("act_place", "Montar", "Set up"),
    ("act_plant", "Plantar: {0}", "Plant: {0}"),
    ("act_pry_door", "Arrombar porta", "Pry door open"),
    ("act_put_out_fire", "Apagar fogueira", "Put out fire"),
    ("act_read", "Ler: {0}", "Read: {0}"),
    ("act_refuel_generator", "Abastecer gerador", "Refuel generator"),
    ("act_refuel_vehicle", "Abastecer veículo", "Refuel vehicle"),
    ("act_remove_barricade", "Remover barricada", "Remove barricade"),
    ("act_search", "Vasculhar: {0}", "Search: {0}"),
    ("act_search_corpse", "Revistar corpo", "Search body"),
    ("act_sleep", "Dormir", "Sleep"),
    ("act_smash_car_window", "Quebrar vidro do carro", "Smash car window"),
    ("act_smash_window", "Quebrar janela", "Smash window"),
    ("act_start_engine", "Dar partida", "Start engine"),
    ("act_take_pills", "Tomar comprimido", "Take pill"),
    ("act_treat", "Tratar: {0}", "Treat: {0}"),
    ("act_trunk", "Abrir porta-malas", "Open trunk"),
    ("act_try_door", "Tentar abrir a porta", "Try the door"),
    ("act_try_vehicle_door", "Tentar abrir a porta", "Try the door"),
    ("act_unlock_vehicle", "Destrancar: {0}", "Unlock: {0}"),
    ("act_wash", "Lavar-se", "Wash up"),
    ("act_watch_tv", "Ver TV", "Watch TV"),
    ("act_water_crop", "Regar planta", "Water crop"),
    ("act_wear", "Vestir: {0}", "Put on: {0}"),
]
for k, pt, en in A:
    add("act_ (static)" if k not in ("act_generator_on", "act_generator_off") else "extra", k, pt, en)

# ---------------------------------------------------------- context menu
C = [
    ("ctx_apply", "Aplicar", "Apply"),
    ("ctx_drink", "Beber", "Drink"),
    ("ctx_drop", "Largar no chão", "Drop"),
    ("ctx_eat", "Comer", "Eat"),
    ("ctx_eat_half", "Comer metade", "Eat half"),
    ("ctx_empty_fluid", "Esvaziar", "Empty out"),
    ("ctx_equip_primary", "Empunhar (mão principal)", "Equip (main hand)"),
    ("ctx_equip_secondary", "Empunhar (outra mão)", "Equip (off hand)"),
    ("ctx_hotbar", "Pôr no atalho", "Assign to hotbar"),
    ("ctx_hotbar_clear", "Tirar do atalho", "Remove from hotbar"),
    ("ctx_hotbar_slot", "Atalho {0}: {1}", "Slot {0}: {1}"),
    ("ctx_open_health", "Abrir saúde", "Open health"),
    ("ctx_place", "Posicionar", "Place"),
    ("ctx_put", "Pôr em: {0}", "Put in: {0}"),
    ("ctx_read", "Ler", "Read"),
    ("ctx_split", "Dividir pilha", "Split stack"),
    ("ctx_take", "Pegar", "Take"),
    ("ctx_take_one", "Pegar um", "Take one"),
    ("ctx_take_pill", "Tomar comprimido", "Take pill"),
    ("ctx_to_bag", "Pôr na mochila", "Move to backpack"),
    ("ctx_to_main", "Pôr no inventário", "Move to inventory"),
    ("ctx_unequip", "Desequipar", "Unequip"),
    ("ctx_unload", "Descarregar", "Unload"),
    ("ctx_use", "Usar", "Use"),
    ("ctx_wear", "Vestir", "Wear"),
]
for k, pt, en in C:
    add("ctx_", k, pt, en)

# ---------------------------------------------------------------- events
E = [
    ("ev_alarm", "Um alarme disparou por perto.", "An alarm is going off nearby."),
    ("ev_gunshots", "Tiros ao longe.", "Gunshots in the distance."),
    ("ev_helicopter", "Um helicóptero passa baixo. Eles vão atrás do barulho.", "A helicopter passes low. They follow the noise."),
    ("ev_migration", "Uma horda se move por perto.", "A horde is moving nearby."),
    ("ev_scream", "Um grito, em algum lugar.", "A scream, somewhere."),
]
for k, pt, en in E:
    add("ev_", k, pt, en)

R = [
    ("msg_radio_day0", "Rádio: \"…permaneçam em casa, portas trancadas. Equipes da Defesa Civil estão a caminho.\"",
     "Radio: \"…stay indoors, doors locked. Civil Defense teams are on their way.\""),
    ("msg_radio_day1", "Rádio: \"…abrigo no ginásio municipal até as dezoito horas. Tragam documentos e água.\"",
     "Radio: \"…shelter at the municipal gym until six p.m. Bring ID and water.\""),
    ("msg_radio_day2", "Rádio: \"…o abrigo do ginásio está fechado. Repito: não se dirijam ao ginásio.\"",
     "Radio: \"…the gym shelter is closed. Repeat: do not go to the gym.\""),
    ("msg_radio_day3", "Rádio: uma gravação automática repete instruções de evacuação para uma cidade vazia.",
     "Radio: an automated recording repeats evacuation orders to an empty town."),
    ("msg_radio_day4", "Rádio: só chiado em todas as frequências.", "Radio: static on every frequency."),
]
for k, pt, en in R:
    add("msg_radio_day", k, pt, en)

# ------------------------------------------------------------------- HUD
H = [
    ("hud_bare_hands", "Mãos vazias", "Bare hands"),
    ("hud_date", "{0} de {1} · Dia {2} · {3}", "{1} {0} · Day {2} · {3}"),
    ("hud_endurance", "Fôlego", "Endurance"),
    ("hud_health", "Saúde", "Health"),
    ("hud_sleeping", "Dormindo… {0}", "Sleeping… {0}"),
]
for k, pt, en in H:
    add("hud_ (static)", k, pt, en)
for k, pt, en in [
    ("hud_power_on", "Energia: ligada", "Power: on"),
    ("hud_power_off", "Energia: cortada", "Power: cut"),
    ("hud_water_on", "Água: ligada", "Water: running"),
    ("hud_water_off", "Água: cortada", "Water: cut"),
]:
    add("extra", k, pt, en)

# ------------------------------------------------------------ item state
for k, pt, en in [
    ("item.empty", "Vazio", "Empty"),
    ("item.rotten", "Podre", "Rotten"),
    ("item.stale", "Estragando", "Stale"),
]:
    add("item.", k, pt, en)

for k, pt, en in [
    ("label_corpse", "Corpo", "Body"),
    ("label_glovebox", "Porta-luvas", "Glovebox"),
    ("label_trunk", "Porta-malas", "Trunk"),
]:
    add("label_", k, pt, en)

# -------------------------------------------------------------- messages
M = [
    ("msg_arc_complete", "História reunida: {0}.", "Story pieced together: {0}."),
    ("msg_autosaved", "Jogo salvo automaticamente.", "Autosaved."),
    ("msg_battery_dead", "Sem bateria.", "The battery is dead."),
    ("msg_blocked", "Algo bloqueia a passagem.", "Something blocks the way."),
    ("msg_cant_equip", "Isso não vai nesse espaço.", "That doesn't go in that slot."),
    ("msg_cant_place", "Não dá para pôr aqui.", "Can't place that here."),
    ("msg_cant_sleep_danger", "Impossível dormir com eles tão perto.", "You can't sleep with them this close."),
    ("msg_cant_use", "{0}: não há como usar.", "No way to use {0}."),
    ("msg_car_alarm", "O alarme do carro disparou.", "The car alarm is going off."),
    ("msg_clothes_saved", "A roupa segurou o golpe ({0}).", "Your clothing took the hit ({0})."),
    ("msg_container_empty", "Não há nada dentro.", "There's nothing in it."),
    ("msg_container_full", "Não cabe mais nada.", "No room left."),
    ("msg_craft_failed", "Faltou material. Nada foi feito.", "Materials ran short. Nothing was made."),
    ("msg_crafted", "Fabricado: {0}.", "Crafted: {0}."),
    ("msg_crash_hurt", "O impacto te joga contra o painel.", "The impact throws you into the dash."),
    ("msg_crop_state", "{0} · estágio {1}/4 · água {2}% · saúde {3}%", "{0} · stage {1}/4 · water {2}% · health {3}%"),
    ("msg_cut_glass", "Você se corta no vidro.", "You cut yourself on the glass."),
    ("msg_door_kicked_open", "A porta cede.", "The door gives way."),
    ("msg_door_locked", "Trancada.", "It's locked."),
    ("msg_door_pried", "A fechadura cede.", "The lock gives."),
    ("msg_dragged_down", "Eles te derrubam.", "They drag you down."),
    ("msg_engine_failed_try_again", "O motor engasga e morre. Tente de novo.", "The engine sputters and dies. Try again."),
    ("msg_engine_wont_start", "O motor não pega.", "The engine won't turn over."),
    ("msg_filled", "Recipientes cheios.", "Containers filled."),
    ("msg_flashlight_dead", "A lanterna apagou. Sem bateria.", "The flashlight dies. The battery is flat."),
    ("msg_food_poison", "O estômago revira. Algo estava estragado.", "Your stomach turns. Something was off."),
    ("msg_fuel_filled", "Galão cheio.", "Fuel can filled."),
    ("msg_generator_fuel", "Combustível no gerador: {0} L.", "Generator fuel: {0} L."),
    ("msg_generator_no_fuel", "O gerador está sem combustível.", "The generator has no fuel."),
    ("msg_gun_broke", "{0} emperrou de vez.", "{0} has jammed for good."),
    ("msg_harvested", "Colheu {1}× {0}.", "Harvested {1}× {0}."),
    ("msg_hotbar_missing", "Sem {0} com você.", "You don't have {0}."),
    ("msg_in_vehicle", "No volante. [Interagir] para sair.", "Behind the wheel. [Interact] to get out."),
    ("msg_memory_found", "Uma memória de Santa Aurora. Está no caderno.", "A memory of Santa Aurora. It's in your journal."),
    ("msg_missing", "Falta: {0}.", "Missing: {0}."),
    ("msg_need_fuel_can", "Você precisa de um galão.", "You need a fuel can."),
    ("msg_need_key", "Sem a chave, e você não sabe fazer ligação direta.", "No key, and you don't know how to hotwire it."),
    ("msg_need_tool", "Precisa de: {0}.", "You need: {0}."),
    ("msg_no_ammo", "Pente vazio.", "Empty magazine."),
    ("msg_no_ammo_reload", "Sem munição para recarregar.", "No ammo to reload."),
    ("msg_no_flashlight", "Você não tem lanterna.", "You have no flashlight."),
    ("msg_no_water", "Não há água.", "There's no water."),
    ("msg_no_wound_to_treat", "Nenhum ferimento que isso trate.", "No wound this can treat."),
    ("msg_not_hungry", "Sem fome agora.", "You're not hungry."),
    ("msg_not_tired", "Sem sono agora.", "You're not tired."),
    ("msg_nothing_here", "Nada aqui.", "Nothing here."),
    ("msg_out_of_fuel", "O tanque secou. O motor morre.", "The tank runs dry. The engine dies."),
    ("msg_place_hint", "[Atacar] posicionar · [Mirar] cancelar · [Recarregar] girar", "[Attack] place · [Aim] cancel · [Reload] rotate"),
    ("msg_power_off", "A energia caiu. A cidade escureceu.", "The power is gone. The town goes dark."),
    ("msg_pry_failed", "A fechadura resiste.", "The lock holds."),
    ("msg_pump_no_power", "Sem energia, a bomba não funciona.", "Without power, the pump is dead."),
    ("msg_read_book", "Leitura concluída. {0} evolui mais rápido.", "Finished reading. {0} now improves faster."),
    ("msg_refueled", "Abasteceu {0} L.", "Added {0} L of fuel."),
    ("msg_save_failed", "Falha ao salvar o jogo.", "Save failed."),
    ("msg_saved", "Jogo salvo.", "Game saved."),
    ("msg_screenshot", "Captura de tela salva.", "Screenshot saved."),
    ("msg_seed_hint", "Sementes vão num canteiro.", "Seeds go in a garden plot."),
    ("msg_tainted_water", "A água tinha gosto ruim.", "The water tasted wrong."),
    ("msg_too_dark_read", "Escuro demais para ler.", "Too dark to read."),
    ("msg_too_heavy", "Peso demais para carregar.", "Too heavy to carry."),
    ("msg_treatment_failed", "O tratamento não funcionou.", "The treatment didn't take."),
    ("msg_tv_news", "Plantão: ruas bloqueadas, hospitais lotados. \"Fiquem em casa.\"", "Breaking news: roads blocked, hospitals full. \"Stay indoors.\""),
    ("msg_tv_static", "Só chiado.", "Only static."),
    ("msg_vehicle_locked", "Porta trancada.", "The door is locked."),
    ("msg_vehicle_state", "Motor {0}% · Bateria {1}% · Combustível {2} L · Lataria {3}% · Pneus {4}%",
     "Engine {0}% · Battery {1}% · Fuel {2} L · Body {3}% · Tires {4}%"),
    ("msg_water_off", "As torneiras secaram.", "The taps have run dry."),
    ("msg_weapon_broke", "{0} quebrou.", "{0} broke."),
    ("msg_welcome", "{0}. Santa Aurora caiu. Ninguém virá buscar você.", "{0}. Santa Aurora has fallen. No one is coming for you."),
    ("msg_woken", "Você acorda com um barulho. Eles estão aqui.", "You wake to a noise. They're here."),
    ("msg_you_died", "Você morreu.", "You died."),
]
for k, pt, en in M:
    add("msg_ (static)", k, pt, en)
for k, pt, en in [
    ("msg_generator_on", "Gerador ligado.", "Generator running."),
    ("msg_generator_off", "Gerador desligado.", "Generator off."),
]:
    add("extra", k, pt, en)

# ------------------------------------------------------- windows (static)
W = [
    ("win_all", "Tudo", "All"),
    ("win_apply_item", "Aplicar: {0} ({1})", "Apply: {0} ({1})"),
    ("win_bag_inv", "{0} · {1} / {2} kg", "{0} · {1} / {2} kg"),
    ("win_battery", "Bateria: {0}%", "Battery: {0}%"),
    ("win_book_boost", "(livro lido)", "(book read)"),
    ("win_build_help", "Clique em Posicionar e escolha o local. [Recarregar] gira, [Mirar] cancela.", "Press Place, then pick a spot. [Reload] rotates, [Aim] cancels."),
    ("win_build_hp", "Resistência: {0}", "Durability: {0}"),
    ("win_build_pick", "Escolha algo para construir.", "Pick something to build."),
    ("win_build_place", "Posicionar", "Place"),
    ("win_carry", "Carga: {0} / {1} kg", "Load: {0} / {1} kg"),
    ("win_close", "Fechar", "Close"),
    ("win_cond_antibiotic", "Sob antibiótico", "On antibiotics"),
    ("win_cond_bleeding", "Sangrando", "Bleeding"),
    ("win_cond_fever", "Febre", "Fever"),
    ("win_cond_fracture", "Fratura", "Fracture"),
    ("win_cond_pain", "Dor {0}", "Pain {0}"),
    ("win_cond_painkiller", "Sob analgésico", "On painkillers"),
    ("win_cond_poison", "Intoxicação alimentar", "Food poisoning"),
    ("win_cond_sick", "Resfriado", "Sick"),
    ("win_cond_temp", "{0} °C", "{0} °C"),
    ("win_condition", "Estado: {0}%", "Condition: {0}%"),
    ("win_craft", "Fabricar", "Craft"),
    ("win_empty", "(vazio)", "(empty)"),
    ("win_encumbered", "(sobrecarga)", "(overloaded)"),
    ("win_food_stats", "Sacia {0} · {1} kcal", "Satiety {0} · {1} kcal"),
    ("win_ground", "Chão", "Ground"),
    ("win_gun_stats", "Dano {0} · Alcance {1} · Pente {2}/{3} · {4}", "Damage {0} · Range {1} · Mag {2}/{3} · {4}"),
    ("win_health_total", "Saúde geral: {0}", "Overall health: {0}"),
    ("win_inputs", "Materiais:", "Materials:"),
    ("win_inv_help", "Clique direito: opções · Clique duplo: mover · Arraste entre as listas", "Right-click: options · Double-click: move · Drag between lists"),
    ("win_main_inv", "Inventário · {0} kg", "Inventory · {0} kg"),
    ("win_map_help", "Roda: zoom · Arrastar: mover · Clique direito: centralizar em você · Só aparece o que você já viu (as zonas seguras sempre aparecem)", "Wheel: zoom · Drag: pan · Right-click: centre on you · Only what you have seen is shown (safe zones always are)"),
    ("win_melee_stats", "Dano {0} · Alcance {1} · Velocidade {2}", "Damage {0} · Reach {1} · Speed {2}"),
    ("win_memories_count", "Memórias encontradas: {0} / {1}", "Memories found: {0} / {1}"),
    ("win_memories_intro", "Bilhetes, cartas, fotos e gravações espalhados pela cidade contam o que houve aqui. O que você encontrar fica neste caderno.",
     "Notes, letters, photos and recordings scattered across town tell what happened here. Whatever you find is kept in this journal."),
    ("win_memory_pick", "Escolha uma memória na lista.", "Pick a memory from the list."),
    ("win_memory_unknown", "— ainda não encontrada —", "— not yet found —"),
    ("win_minutes", "Tempo: {0} min", "Time: {0} min"),
    ("win_no_recipes", "Nenhuma receita disponível.", "No recipes available."),
    ("win_no_treatment", "Você não tem nada que trate esse ferimento.", "You have nothing to treat this."),
    ("win_no_wounds", "Sem ferimentos.", "No wounds."),
    ("win_only_available", "Só o que dá para fazer", "Craftable only"),
    ("win_result", "Resultado: {0}", "Makes: {0}"),
    ("win_show_ground", "Ver o chão", "Show ground"),
    ("win_skill_req", "{0} nível {1}", "{0} level {1}"),
    ("win_station", "Requer: {0}", "Requires: {0}"),
    ("win_stats_line", "{0} dias · {1} abates · {2} km · {3} itens fabricados · {4} construções", "{0} days · {1} kills · {2} km · {3} crafted · {4} built"),
    ("win_take_all", "Pegar tudo", "Take all"),
    ("win_take_item", "Tomar: {0} ({1})", "Take: {0} ({1})"),
    ("win_tools", "Ferramentas: {0}", "Tools: {0}"),
    ("win_traits", "Características: {0}", "Traits: {0}"),
    ("win_treatments", "Tratamentos:", "Treatments:"),
    ("win_w_bandage_dirty", "Atadura suja", "Dirty bandage"),
    ("win_w_bandaged", "Com atadura", "Bandaged"),
    ("win_w_bleeding", "Sangramento", "Bleeding"),
    ("win_w_disinfected", "Antisséptico aplicado", "Disinfected"),
    ("win_w_embedded", "Corpo estranho", "Foreign object"),
    ("win_w_heal", "Cura em ~{0} h", "Heals in ~{0} h"),
    ("win_w_infected", "Infecção", "Infected"),
    ("win_w_splinted", "Com tala", "Splinted"),
    ("win_w_sutured", "Com pontos", "Stitched"),
    ("win_weight", "Peso: {0} kg", "Weight: {0} kg"),
]
for k, pt, en in W:
    add("win_ (static)", k, pt, en)

for k, pt, en in [
    ("win_tab_memories", "Memórias", "Memories"),
    ("win_tab_stats", "Estatísticas", "Statistics"),
]:
    add("win_tab_", k, pt, en)

# Extra: window titles, wound severity, journal stats rows (not in the brief).
for k, pt, en in [
    ("win_inventory", "Inventário", "Inventory"),
    ("win_health", "Saúde", "Health"),
    ("win_skills", "Habilidades", "Skills"),
    ("win_map", "Mapa", "Map"),
    ("win_build", "Construir", "Build"),
    ("win_crafting", "Fabricar", "Crafting"),
    ("win_journal", "Caderno", "Journal"),
    ("win_sev_low", "leve", "minor"),
    ("win_sev_mid", "considerável", "moderate"),
    ("win_sev_high", "grave", "severe"),
    ("win_st_days", "Dias sobrevividos", "Days survived"),
    ("win_st_date", "Data", "Date"),
    ("win_st_kills", "Abates", "Kills"),
    ("win_st_distance", "Distância percorrida", "Distance travelled"),
    ("win_st_shots", "Disparos", "Shots fired"),
    ("win_st_crafted", "Itens fabricados", "Items crafted"),
    ("win_st_built", "Construções", "Structures built"),
    ("win_st_looted", "Itens saqueados", "Items looted"),
    ("win_st_slept", "Horas dormidas", "Hours slept"),
    ("win_st_memories", "Memórias", "Memories found"),
    ("win_st_mode", "Modo", "Mode"),
]:
    add("extra", k, pt, en)

# -------------------------------------------------------------- tutorial
# Args (hud.gd _update_tutorial): {0} move keys, {1} interact, {2} inventory,
# {3} push, {4} health, {5} sneak, {6} build.
for k, pt, en in [
    ("tut_move", "[{0}] para andar. Fique longe das ruas principais.", "[{0}] to move. Stay off the main streets."),
    ("tut_interact", "[{1}] interage com o que está à frente: portas, móveis, corpos.", "[{1}] interacts with what's in front of you: doors, furniture, bodies."),
    ("tut_inventory", "[{2}] abre o inventário. Clique direito num item para ver as opções.", "[{2}] opens the inventory. Right-click an item for options."),
    ("tut_combat", "Ataque na direção do cursor. [{3}] empurra quem chegar perto demais.", "Attack toward the cursor. [{3}] shoves anything that gets too close."),
    ("tut_needs", "Fome, sede e sono pesam. [{4}] mostra seus ferimentos. Trate-os cedo.", "Hunger, thirst and sleep wear you down. [{4}] shows your wounds. Treat them early."),
    ("tut_stealth", "[{5}] para andar agachado. Eles seguem o som e a luz.", "[{5}] to sneak. They follow sound and light."),
    ("tut_build", "[{6}] abre a construção. Barricadas compram tempo, não segurança.", "[{6}] opens building. Barricades buy time, not safety."),
    ("tut_end", "Isso é tudo. Dure o quanto puder.", "That's all. Last as long as you can."),
]:
    add("tut_", k, pt, en)

# ------------------------------------------------------------ props
CROPS = {"cabbage": ("Repolho", "Cabbage"), "carrot": ("Cenoura", "Carrot"), "corn": ("Milho", "Corn"),
         "potato": ("Batata", "Potato"), "strawberry": ("Morango", "Strawberry"), "tomato": ("Tomate", "Tomato")}
STAGES = [("broto", "sprout"), ("crescendo", "growing"), ("quase pronto", "almost ready"), ("pronto", "ready")]
P = {
    "armchair": ("Poltrona", "Armchair"),
    "bathroom_sink": ("Pia do banheiro", "Bathroom sink"),
    "bathtub": ("Banheira", "Bathtub"),
    "bed_built": ("Cama improvisada", "Makeshift bed"),
    "bed_double": ("Cama de casal", "Double bed"),
    "bed_single": ("Cama de solteiro", "Single bed"),
    "bench": ("Banco", "Bench"),
    "bookshelf": ("Estante", "Bookshelf"),
    "bus_stop": ("Ponto de ônibus", "Bus stop"),
    "bush": ("Arbusto", "Bush"),
    "campfire": ("Fogueira", "Campfire"),
    "campfire_lit": ("Fogueira acesa", "Lit campfire"),
    "car_lift": ("Elevador automotivo", "Car lift"),
    "cardboard_box": ("Caixa de papelão", "Cardboard box"),
    "cash_register": ("Caixa registradora", "Cash register"),
    "chair": ("Cadeira", "Chair"),
    "chair_built": ("Cadeira improvisada", "Makeshift chair"),
    "checkout_counter": ("Balcão do caixa", "Checkout counter"),
    "coat_rack": ("Cabideiro", "Coat rack"),
    "crate_built": ("Caixote improvisado", "Makeshift crate"),
    "crate_wood": ("Caixote de madeira", "Wooden crate"),
    "cupboard": ("Armário", "Cupboard"),
    "desk": ("Escrivaninha", "Desk"),
    "dresser": ("Cômoda", "Dresser"),
    "dumpster": ("Caçamba de lixo", "Dumpster"),
    "farm_plot": ("Canteiro", "Garden plot"),
    "filing_cabinet": ("Arquivo de aço", "Filing cabinet"),
    "fire_hydrant": ("Hidrante", "Fire hydrant"),
    "flowers": ("Flores", "Flowers"),
    "freezer_chest": ("Freezer horizontal", "Chest freezer"),
    "fridge": ("Geladeira", "Fridge"),
    "fridge_display": ("Geladeira expositora", "Display fridge"),
    "gas_pump": ("Bomba de combustível", "Fuel pump"),
    "generator": ("Gerador", "Generator"),
    "gun_rack": ("Armeiro", "Gun rack"),
    "hay_bale": ("Fardo de feno", "Hay bale"),
    "hedge": ("Cerca viva", "Hedge"),
    "hospital_bed": ("Leito hospitalar", "Hospital bed"),
    "jail_bed": ("Catre de cela", "Cell bunk"),
    "kitchen_counter": ("Bancada da cozinha", "Kitchen counter"),
    "kitchen_sink": ("Pia da cozinha", "Kitchen sink"),
    "lamp_floor": ("Luminária de chão", "Floor lamp"),
    "log_pile": ("Pilha de lenha", "Log pile"),
    "mailbox": ("Caixa de correio", "Mailbox"),
    "medical_cabinet": ("Armário de remédios", "Medicine cabinet"),
    "metal_locker": ("Armário de metal", "Metal locker"),
    "nightstand": ("Criado-mudo", "Nightstand"),
    "office_desk": ("Mesa de escritório", "Office desk"),
    "oil_barrel": ("Tambor de óleo", "Oil drum"),
    "pallet": ("Palete", "Pallet"),
    "picnic_table": ("Mesa de piquenique", "Picnic table"),
    "plant_pot": ("Vaso de planta", "Plant pot"),
    "rain_collector": ("Coletor de chuva", "Rain collector"),
    "rock": ("Pedra", "Rock"),
    "school_desk": ("Carteira escolar", "School desk"),
    "shelf_metal": ("Prateleira de metal", "Metal shelf"),
    "shelf_store": ("Gôndola", "Store shelf"),
    "shelf_store_empty": ("Gôndola vazia", "Empty store shelf"),
    "sofa": ("Sofá", "Sofa"),
    "stove": ("Fogão", "Stove"),
    "street_lamp": ("Poste de luz", "Street lamp"),
    "table_built": ("Mesa improvisada", "Makeshift table"),
    "table_wood": ("Mesa de madeira", "Wooden table"),
    "teacher_desk": ("Mesa do professor", "Teacher's desk"),
    "tire_stack": ("Pilha de pneus", "Tire stack"),
    "toilet": ("Vaso sanitário", "Toilet"),
    "toolbox_cabinet": ("Gaveteiro de ferramentas", "Tool cabinet"),
    "traffic_cone": ("Cone de trânsito", "Traffic cone"),
    "trap_snare": ("Armadilha de laço", "Snare trap"),
    "trap_spike": ("Armadilha de estacas", "Spike trap"),
    "trash_can": ("Lixeira", "Trash can"),
    "tree_birch": ("Bétula", "Birch tree"),
    "tree_dead": ("Árvore morta", "Dead tree"),
    "tree_oak": ("Carvalho", "Oak tree"),
    "tree_pine": ("Pinheiro", "Pine tree"),
    "tree_stump": ("Toco de árvore", "Tree stump"),
    "boulder": ("Rocha", "Boulder"),
    "tv_stand": ("Rack da TV", "TV stand"),
    "wardrobe": ("Guarda-roupa", "Wardrobe"),
    "washing_machine": ("Máquina de lavar", "Washing machine"),
    "well": ("Poço", "Well"),
    "workbench": ("Bancada de trabalho", "Workbench"),
    "workbench_built": ("Bancada improvisada", "Makeshift workbench"),
    # v0.3 street, military and safe-zone props
    "ammo_crate": ("Caixa de munição", "Ammo crate"),
    "barricade_wood": ("Barricada de madeira", "Wooden barricade"),
    "body_bag": ("Saco de cadáver", "Body bag"),
    "brick_pile": ("Pilha de tijolos", "Brick pile"),
    "burn_barrel": ("Tambor de fogueira", "Burn barrel"),
    "cement_mixer": ("Betoneira", "Cement mixer"),
    "concrete_barrier": ("Barreira de concreto", "Concrete barrier"),
    "cot": ("Catre", "Cot"),
    "flag_pole": ("Mastro com bandeira", "Flag pole"),
    "hesco": ("Gabião de defesa", "Blast wall"),
    "market_stall": ("Barraca de feira", "Market stall"),
    "military_crate": ("Caixote militar", "Military crate"),
    "newsstand": ("Banca de jornal", "Newsstand"),
    "pipe_stack": ("Pilha de canos", "Pipe stack"),
    "portable_toilet": ("Banheiro químico", "Portable toilet"),
    "radio_mast": ("Antena de rádio", "Radio mast"),
    "razor_wire": ("Arame farpado", "Razor wire"),
    "rubble": ("Entulho", "Rubble"),
    "sandbags": ("Sacos de areia", "Sandbags"),
    "scaffold": ("Andaime", "Scaffold"),
    "shopping_cart": ("Carrinho de compras", "Shopping cart"),
    "supply_crate": ("Caixa de suprimentos", "Supply crate"),
    "tank_trap": ("Ouriço antitanque", "Tank trap"),
    "tent_army": ("Barraca militar", "Army tent"),
    "tent_camp": ("Barraca de acampamento", "Camping tent"),
    "watchtower": ("Torre de vigia", "Watchtower"),
    "water_tank": ("Caixa-d'água", "Water tank"),
}
props = sorted(json.load(open(sys.argv[2]))["props"].keys())
for p in props:
    if p in P:
        pt, en = P[p]
    elif p.startswith("crop_"):
        _, c, st = p.rsplit("_", 2) if p.count("_") >= 2 else (None, None, None)
        c = p[len("crop_"):p.rindex("_")]
        st = int(p[p.rindex("_") + 1:])
        pt = "%s (%s)" % (CROPS[c][0], STAGES[st][0])
        en = "%s (%s)" % (CROPS[c][1], STAGES[st][1])
    elif p.startswith("grass_tuft_"):
        pt, en = "Capim", "Grass tuft"
    else:
        raise SystemExit("no name for prop " + p)
    add("prop_", "prop_" + p, pt, en)
add("extra", "prop_generator_placed", "Gerador", "Generator")

# ------------------------------------------------------------ body parts
for k, pt, en in [
    ("head", "Cabeça", "Head"), ("neck", "Pescoço", "Neck"), ("torso", "Tórax", "Torso"),
    ("abdomen", "Abdome", "Abdomen"), ("arm_l", "Braço esq.", "Left arm"), ("arm_r", "Braço dir.", "Right arm"),
    ("hand_l", "Mão esq.", "Left hand"), ("hand_r", "Mão dir.", "Right hand"), ("leg_l", "Perna esq.", "Left leg"),
    ("leg_r", "Perna dir.", "Right leg"), ("foot_l", "Pé esq.", "Left foot"), ("foot_r", "Pé dir.", "Right foot"),
]:
    add("part_", "part_" + k, pt, en)

for k, pt, en in [
    ("scratch", "Arranhão", "Scratch"), ("laceration", "Laceração", "Laceration"), ("bite", "Mordida", "Bite"),
    ("deep", "Corte profundo", "Deep wound"), ("fracture", "Fratura", "Fracture"), ("burn", "Queimadura", "Burn"),
    ("bullet", "Ferimento a bala", "Gunshot wound"), ("glass", "Corte de vidro", "Glass cut"),
]:
    add("wound_", "wound_" + k, pt, en)

# combat.gd: msg_wound_<kind>, {0} = body part name
for k, pt, en in [
    ("scratch", "Arranhão — {0}.", "Scratched — {0}."),
    ("laceration", "Laceração — {0}.", "Torn open — {0}."),
    ("bite", "Mordida — {0}.", "Bitten — {0}."),
]:
    add("msg_wound_", "msg_wound_" + k, pt, en)

# ------------------------------------------------------------- statuses
ST = [
    ("hunger", "Fome", "Hungry", "O estômago reclama. Coma algo.", "Your stomach aches. Eat something."),
    ("thirst", "Sede", "Thirsty", "Beba água antes que a cabeça comece a girar.", "Drink before your head starts to spin."),
    ("tired", "Sono", "Tired", "Os olhos pesam. Durma num lugar seguro.", "Your eyes are heavy. Sleep somewhere safe."),
    ("exhausted_endurance", "Exaustão", "Exhausted", "Sem fôlego. Pare antes de lutar ou correr.", "Out of breath. Rest before you fight or run."),
    ("pain", "Dor", "Pain", "Movimentos lentos, mira trêmula. Analgésicos ajudam.", "Slower moves, shaky aim. Painkillers help."),
    ("bleeding", "Sangramento", "Bleeding", "Você está perdendo sangue. Faça um curativo já.", "You are losing blood. Bandage it now."),
    ("panic", "Pânico", "Panic", "Mãos tremem, a visão estreita. Afaste-se deles.", "Hands shake, vision narrows. Get away from them."),
    ("stress", "Estresse", "Stressed", "A tensão se acumula. Descanse, leia, coma algo decente.", "Tension builds. Rest, read, eat something decent."),
    ("bored", "Tédio", "Bored", "Nada para ocupar a mente. Leia ou ouça algo.", "Nothing to occupy the mind. Read or listen to something."),
    ("unhappy", "Tristeza", "Unhappy", "O peso de tudo isso. Pequenos confortos ajudam.", "The weight of it all. Small comforts help."),
    ("hygiene", "Sujeira", "Dirty", "Coberto de sangue e terra. Lave-se quando puder.", "Caked in blood and dirt. Wash when you can."),
    ("wet", "Roupa molhada", "Wet", "Roupa encharcada. Você perde calor mais rápido.", "Soaked through. You lose heat faster."),
    ("sick", "Mal-estar", "Sick", "Náusea e fraqueza. Descanse e beba água.", "Nausea and weakness. Rest and drink water."),
    ("zombie_infection", "Infecção", "Infected", "Febre que não cede. Algo está errado no seu sangue.", "A fever that won't break. Something is wrong in your blood."),
    ("fracture", "Fratura", "Fracture", "Osso quebrado. Imobilize com uma tala.", "Broken bone. Set it with a splint."),
    ("cold", "Frio", "Cold", "O corpo perde calor. Agasalhe-se ou ache fogo.", "Your body is losing heat. Dress warmer or find a fire."),
    ("hot", "Calor", "Overheated", "O corpo superaquece. Tire camadas e beba água.", "Your body is overheating. Shed layers and drink."),
    ("drunk", "Embriaguez", "Drunk", "Reflexos lentos, passos incertos.", "Slow reflexes, unsteady steps."),
    ("encumbered", "Sobrecarga", "Encumbered", "Peso demais. Você anda devagar e cansa rápido.", "Carrying too much. You move slowly and tire fast."),
    ("injured", "Ferimentos", "Injured", "Há ferimentos para tratar. Veja a saúde.", "You have wounds to tend. Check your health."),
]
for i, pt, en, dpt, den in ST:
    add("status_", "status_" + i, pt, en)
    add("status_", "status_" + i + "_desc", dpt, den)

# ----------------------------------------------------------------- tags
# tag_hammer is in the static list and written here once.
T = [
    ("axe", "Machado", "Axe"), ("bait", "Isca", "Bait"), ("blunt", "Objeto contundente", "Blunt object"),
    ("can_opener", "Abridor de latas", "Can opener"), ("container_water", "Recipiente para água", "Water container"),
    ("cooking_pan", "Frigideira", "Frying pan"), ("cooking_pot", "Panela", "Cooking pot"),
    ("cotton", "Tecido de algodão", "Cotton fabric"), ("denim", "Jeans", "Denim"), ("dirty", "Item sujo", "Dirty item"),
    ("firestarter", "Algo para fazer fogo", "Fire starter"), ("fishing_rod", "Vara de pesca", "Fishing rod"),
    ("fuel_source", "Algo que queime", "Something to burn"), ("hammer", "Martelo", "Hammer"),
    ("jack", "Macaco", "Car jack"), ("knife", "Faca", "Knife"), ("leather", "Couro", "Leather"),
    ("light_source", "Fonte de luz", "Light source"), ("lighter", "Isqueiro", "Lighter"),
    ("lug_wrench", "Chave de roda", "Lug wrench"), ("needle", "Agulha", "Needle"), ("pen", "Caneta", "Pen"),
    ("pickaxe", "Picareta", "Pickaxe"),
    ("radio", "Rádio", "Radio"), ("saw", "Serrote", "Saw"), ("screwdriver", "Chave de fenda", "Screwdriver"),
    ("sewing", "Material de costura", "Sewing supplies"), ("sharp", "Algo afiado", "Something sharp"),
    ("shovel", "Pá", "Shovel"), ("sterile", "Algo estéril", "Something sterile"),
    ("tinned", "Comida enlatada", "Canned food"), ("wrench", "Chave inglesa", "Wrench"),
]
for k, pt, en in T:
    add("tag_" if k != "hammer" else "tag_hammer (static)", "tag_" + k, pt, en)

for k, pt, en in [("fire", "Fogo", "Fire"), ("stove", "Fogão", "Stove"), ("workbench", "Bancada", "Workbench")]:
    add("station_", "station_" + k, pt, en)

for k, pt, en in [("clear", "Céu limpo", "Clear"), ("cloudy", "Nublado", "Cloudy"), ("rain", "Chuva", "Rain"),
                  ("storm", "Tempestade", "Storm"), ("fog", "Neblina", "Fog")]:
    add("weather_", "weather_" + k, pt, en)

for k, pt, en in [("summer", "Verão", "Summer"), ("autumn", "Outono", "Autumn"),
                  ("winter", "Inverno", "Winter"), ("spring", "Primavera", "Spring")]:
    add("season_", "season_" + k, pt, en)

MPT = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]
MEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
for i in range(12):
    add("month_", "month_%d" % (i + 1), MPT[i], MEN[i])

for k, pt, en in [("primary", "Mão principal", "Main hand"), ("secondary", "Outra mão", "Off hand"),
                  ("back", "Costas", "Back"), ("head", "Cabeça", "Head"), ("torso", "Tronco", "Torso"),
                  ("torso_outer", "Agasalho", "Outerwear"), ("legs", "Pernas", "Legs"), ("feet", "Pés", "Feet"),
                  ("hands", "Mãos", "Hands")]:
    add("slot_", "slot_" + k, pt, en)

for k, pt, en in [("cooking", "Culinária", "Cooking"), ("electrical", "Elétrica", "Electrical"),
                  ("farming", "Cultivo", "Farming"), ("fishing", "Pesca", "Fishing"),
                  ("materials", "Materiais", "Materials"), ("mechanics", "Mecânica", "Mechanics"),
                  ("medical", "Medicina", "Medical"), ("survival", "Sobrevivência", "Survival"),
                  ("weapons", "Armas", "Weapons")]:
    add("rcat_", "rcat_" + k, pt, en)

for k, pt, en in [("defense", "Defesa", "Defense"), ("storage", "Armazenamento", "Storage"),
                  ("farming", "Cultivo", "Farming"), ("survival", "Sobrevivência", "Survival"),
                  ("structure", "Estrutura", "Structure"), ("furniture", "Móveis", "Furniture")]:
    add("bcat_", "bcat_" + k, pt, en)

for k, pt, en in [("radio", "Gravação de rádio", "Radio recording"), ("letter", "Carta", "Letter"),
                  ("diary", "Página de diário", "Diary page"), ("photo", "Fotografia", "Photograph"),
                  ("note", "Bilhete", "Note"), ("document", "Documento", "Document")]:
    add("mem_type_", "mem_type_" + k, pt, en)

for k, pt, en in [("sedan_red", "Sedã vermelho", "Red sedan"), ("sedan_blue", "Sedã azul", "Blue sedan"),
                  ("sedan_white", "Sedã branco", "White sedan"), ("sedan_black", "Sedã preto", "Black sedan"),
                  ("pickup_green", "Picape verde", "Green pickup"), ("pickup_gray", "Picape cinza", "Gray pickup"),
                  ("van_white", "Van branca", "White van"), ("police", "Viatura da polícia", "Police car"),
                  ("wreck_burnt", "Carcaça queimada", "Burnt-out wreck"),
                  ("army_jeep", "Jipe militar", "Army jeep"), ("army_truck", "Caminhão militar", "Army truck")]:
    add("vehicle_", "vehicle_" + k, pt, en)

for k, pt, en in [("water", "Água", "Water"), ("tainted_water", "Água contaminada", "Tainted water"),
                  ("gasoline", "Gasolina", "Gasoline")]:
    add("fluid.", "fluid." + k, pt, en)

# Extra: fire_system.gd / fishing.gd / throw, added to src/ during this task.
for k, pt, en in [
    ("act_douse", "Apagar o fogo", "Douse fire"),
    ("act_douse_need_water", "Apagar o fogo (sem água)", "Douse fire (no water)"),
    ("act_fish", "Pescar", "Fish"),
    ("act_fish_need_rod", "Pescar (sem vara)", "Fish (no rod)"),
    ("act_fishing", "Pescar", "Fish"),
    ("act_throw", "Arremessar", "Throw"),
    ("ev_fire", "Fumaça no horizonte. Algo está queimando.", "Smoke on the horizon. Something is burning."),
    ("msg_burning", "O fogo te queima.", "The fire burns you."),
    ("msg_fire_out", "O fogo apagou.", "The fire is out."),
    ("msg_fish_caught", "Pescou: {0}.", "Caught: {0}."),
    ("msg_fish_none", "Nada mordeu a isca.", "Nothing bites."),
    ("msg_need_rod", "Você precisa de uma vara de pesca.", "You need a fishing rod."),
    ("msg_need_water_fire", "Precisa de água para apagar o fogo.", "You need water to put out the fire."),
    ("msg_rod_broke", "A vara de pesca quebrou.", "The fishing rod snapped."),
]:
    add("extra (new code)", k, pt, en)

# Building types (v0.2 endless map): shown when the player walks into one.
add("extra (new code)", "msg_enter_building", "Você entrou: {0}", "You entered: {0}")
for k, pt, en in [
    ("apartments", "Prédio de apartamentos", "Apartment building"),
    ("bakery", "Padaria", "Bakery"),
    ("bar", "Bar", "Bar"),
    ("barn", "Celeiro", "Barn"),
    ("church", "Igreja", "Church"),
    ("clinic", "Clínica", "Clinic"),
    ("clothing", "Loja de roupas", "Clothing store"),
    ("fire_station", "Corpo de bombeiros", "Fire station"),
    ("gas_station", "Posto de gasolina", "Gas station"),
    ("hardware", "Loja de ferragens", "Hardware store"),
    ("hospital", "Hospital abandonado", "Abandoned hospital"),
    ("house", "Casa", "House"),
    ("mechanic", "Oficina mecânica", "Auto repair shop"),
    ("motel", "Motel", "Motel"),
    ("office", "Prédio de escritórios", "Office building"),
    ("pharmacy", "Farmácia", "Pharmacy"),
    ("police", "Delegacia", "Police station"),
    ("restaurant", "Restaurante", "Restaurant"),
    ("school", "Escola", "School"),
    ("supermarket", "Supermercado", "Supermarket"),
    ("warehouse", "Galpão", "Warehouse"),
    # v0.3
    ("gun_store", "Loja de armas", "Gun store"),
    ("barracks", "Alojamento militar", "Barracks"),
    ("armory", "Arsenal militar", "Military armory"),
    ("command", "Posto de comando", "Command post"),
    ("safehouse", "Abrigo da zona segura", "Safe-zone shelter"),
    ("depot", "Depósito de suprimentos", "Supply depot"),
    ("player_base", "Sua base", "Your base"),
]:
    add("bt_", "bt_" + k, pt, en)

# v0.3: safe zones, military bases and the map markers.
for k, pt, en in [
    ("msg_enter_safezone", "Zona segura. Muros, portão e os melhores suprimentos — nenhum morto nasce aqui dentro.",
     "Safe zone. Walls, a gate and the best supplies — no dead rise in here."),
    ("msg_leave_safezone", "Você saiu da zona segura.", "You left the safe zone."),
    ("msg_enter_military", "Base militar abandonada. Cuidado: soldados infectados.",
     "Abandoned military base. Careful: infected soldiers."),
    ("map_safe_zone", "Zona segura", "Safe zone"),
    ("map_military", "Base militar", "Military base"),
    ("map_distance", "{0} · {1} km", "{0} · {1} km"),
]:
    add("extra (new code)", k, pt, en)

# v0.4: gathering from nature (Gathering) and building your own base.
for k, pt, en in [
    ("act_chop_tree", "Cortar árvore", "Chop down tree"),
    ("act_chop_tree_need", "Cortar árvore (precisa de machado)", "Chop down tree (needs an axe)"),
    ("act_chopping", "Cortando árvore", "Chopping"),
    ("act_clear_stump", "Remover toco", "Clear stump"),
    ("act_mine_rock", "Quebrar pedra", "Break rock"),
    ("act_mine_rock_need", "Quebrar pedra (precisa de picareta)", "Break rock (needs a pickaxe)"),
    ("act_mining", "Quebrando pedra", "Breaking rock"),
    ("act_pick_stones", "Pegar pedras", "Pick up stones"),
    ("act_gather_branches", "Juntar galhos", "Gather branches"),
    ("msg_tree_felled", "Árvore derrubada: {0} tora(s) e {1} galho(s).", "Tree felled: {0} log(s) and {1} branch(es)."),
    ("msg_stump_cleared", "Toco removido: {0} lenha.", "Stump cleared: {0} firewood."),
    ("msg_rock_mined", "+{0} pedra(s). Ainda há pedra nessa rocha.", "+{0} stone(s). There is more in this rock."),
    ("msg_rock_depleted", "+{0} pedra(s).", "+{0} stone(s)."),
    ("msg_branches_gathered", "+{0} galho(s).", "+{0} branch(es)."),
    ("msg_no_branches", "Não sobrou galho bom aqui. Volte amanhã.", "No good branches left here. Come back tomorrow."),
    ("msg_dropped_heavy", "Peso demais: o resto ficou no chão.", "Too heavy: the rest is on the ground."),
    ("act_dismantle_wall", "Desmontar parede", "Dismantle wall"),
    ("act_dismantle_roof", "Desmontar telhado", "Dismantle roof"),
    ("msg_roof_needs_support", "O telhado precisa encostar numa parede ou em outro telhado seu (até {0} quadrados de uma parede).",
     "A roof must touch a wall or another roof of yours (up to {0} tiles from a wall)."),
]:
    add("extra (v0.4)", k, pt, en)

json.dump(S, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
open(OUT, "a").write("\n")
print("total keys:", len(S) - 1)
for f, n in FAM.items():
    print("  %-22s %d" % (f, n))
