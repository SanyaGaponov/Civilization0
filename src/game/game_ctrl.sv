module game_ctrl
  import game_pkg::*;
(
  input  logic                       clk,
  input  logic                       rst,
  input  logic [    NUM_BUTTONS-1:0] press,
  input  logic                       jump,                 // SW0 flipped
  // terrain lookup
  output logic [  MAP_ADDR_BITS-1:0] target_terrain_addr,
  input  logic [   TERRAIN_BITS-1:0] target_terrain,
  // game state, read by drawcon
  output logic [     MAP_X_BITS-1:0] cursor_x,
  output logic [     MAP_Y_BITS-1:0] cursor_y,
  output logic                       current_player,
  output logic                       unit_selected,
  output logic [UNIT_INDEX_BITS-1:0] selected_unit,
  output unit  [      MAX_UNITS-1:0] unit_table,
  output city  [     NUM_CITIES-1:0] city_table,
  output logic                       build_menu,       // picking what to build
  output logic [                1:0] build_menu_type,
  output logic                       game_over,        // one player holds every city
  output logic                       winner
);

  localparam logic [1:0] S_PLAY = 2'd0;
  localparam logic [1:0] S_END_TURN = 2'd1;
  localparam logic [1:0] S_GAME_OVER = 2'd2;  // frozen: only reset restarts
  logic [1:0] state;

  localparam unit P1_START_UNIT = initial_unit(0);  // cursor starts here

  // target is the tile next to the cursor in the pressed direction.
  // a selected unit is always under the cursor.
  logic [MAP_X_BITS-1:0] target_x;
  logic [MAP_Y_BITS-1:0] target_y;
  logic arrow_pressed, target_on_map;

  always_comb begin
    target_x      = cursor_x;
    target_y      = cursor_y;
    target_on_map = 1'b1;
    arrow_pressed = press[BTN_UP] | press[BTN_DOWN] | press[BTN_LEFT] | press[BTN_RIGHT];
    if (press[BTN_UP]) begin
      if (cursor_y == '0) target_on_map = 1'b0;
      else target_y = cursor_y - 1'b1;
    end else if (press[BTN_DOWN]) begin
      if (cursor_y == MAP_Y_BITS'(PLAY_TILES_Y - 1)) target_on_map = 1'b0;
      else target_y = cursor_y + 1'b1;
    end else if (press[BTN_LEFT]) begin
      if (cursor_x == '0) target_on_map = 1'b0;
      else target_x = cursor_x - 1'b1;
    end else if (press[BTN_RIGHT]) begin
      if (cursor_x == MAP_X_BITS'(PLAY_TILES_X - 1)) target_on_map = 1'b0;
      else target_x = cursor_x + 1'b1;
    end
  end

  assign target_terrain_addr = {target_y, target_x};

  // Board checks
  logic [UNIT_INDEX_BITS:0] unit_at_cursor, unit_at_target;  // {found, index}
  assign unit_at_cursor = find_unit(unit_table, cursor_x, cursor_y);
  assign unit_at_target = find_unit(unit_table, target_x, target_y);

  // City under the cursor and under the target: {found, number}
  logic [1:0] city_at_cursor, city_at_target;
  logic       cursor_on_city, cursor_on_own_city;
  assign city_at_cursor     = find_city(cursor_x, cursor_y);
  assign city_at_target     = find_city(target_x, target_y);
  assign cursor_on_city     = city_at_cursor[1];
  assign cursor_on_own_city = city_at_cursor[1] &&
                              city_table[city_at_cursor[0]].owner == current_player;

  // Moving onto an enemy city is how it is captured, so it is an ordinary move;
  // a city with a unit on it is defended, and 'can_attack' below takes over.
  logic can_move;  // target is free land
  assign can_move = target_on_map && is_walkable(
    target_terrain
  ) && !unit_at_target[UNIT_INDEX_BITS];

  logic capturing;  // this move takes an enemy city
  assign capturing = city_at_target[1] && city_table[city_at_target[0]].owner != current_player;

  // Taking it wins the game if every other city is already ours
  logic wins_now;
  always_comb begin
    wins_now = capturing;
    for (int c = 0; c < NUM_CITIES; c++) begin
      if (1'(c) != city_at_target[0] && city_table[c].owner != current_player) wins_now = 1'b0;
    end
  end

  logic [UNIT_INDEX_BITS-1:0] defender;
  logic                       can_attack;
  assign defender = unit_at_target[UNIT_INDEX_BITS-1:0];
  assign can_attack = target_on_map && unit_at_target[UNIT_INDEX_BITS] &&
                      unit_table[defender].player_owner != current_player;

  logic [HP_BITS-1:0] attacker_damage;  // HP the selected unit loses when attacking
  assign attacker_damage = counter_damage(unit_table[selected_unit].unit_type);


  // Slot the cursor jumped to last time, and the next own unit after it
  logic [UNIT_INDEX_BITS-1:0] last_jump;
  logic [  UNIT_INDEX_BITS:0] next_own_unit;  // {found, index}
  assign next_own_unit = find_next_own_unit(unit_table, current_player, last_jump);

  // Any other own unit with moves left?
  logic other_units_can_move;
  always_comb begin
    other_units_can_move = 1'b0;
    for (int i = 0; i < MAX_UNITS; i++) begin
      if (unit_table[i].in_use && unit_table[i].player_owner == current_player &&
          unit_table[i].moves_left != '0 &&
          !(unit_selected && UNIT_INDEX_BITS'(i) == selected_unit))
        other_units_can_move = 1'b1;
    end
  end

  // Cursor start for the next player: their first unit, else a city they own
  logic [MAP_X_BITS-1:0] next_player_start_x;
  logic [MAP_Y_BITS-1:0] next_player_start_y;
  always_comb begin
    next_player_start_x = cursor_x;  // nothing of theirs left: leave the cursor
    next_player_start_y = cursor_y;
    for (int c = 0; c < NUM_CITIES; c++) begin
      if (city_table[c].owner == ~current_player) begin
        next_player_start_x = city_x(1'(c));
        next_player_start_y = city_y(1'(c));
      end
    end
    for (int i = MAX_UNITS - 1; i >= 0; i--) begin
      if (unit_table[i].in_use && unit_table[i].player_owner == ~current_player) begin
        next_player_start_x = unit_table[i].x;
        next_player_start_y = unit_table[i].y;
      end
    end
  end

  // Builds move on when a turn ends, for the player who is about to play.
  // A finished unit appears on the city tile; if something stands there it waits.
  logic [UNIT_INDEX_BITS:0] free_slot;  // {found, index}
  logic [   NUM_CITIES-1:0] build_tick;  // this city's progress moves on
  logic [   NUM_CITIES-1:0] build_done;  // ... and its unit can appear now
  logic                     spawn;  // a unit is placed this turn
  logic                     spawn_city;
  assign free_slot = find_free_slot(unit_table);

  always_comb begin
    logic [UNIT_INDEX_BITS:0] on_city;
    spawn      = 1'b0;
    spawn_city = 1'b0;
    for (int c = 0; c < NUM_CITIES; c++) begin
      on_city       = find_unit(unit_table, city_x(1'(c)), city_y(1'(c)));
      build_tick[c] = (city_table[c].owner == ~current_player) && city_table[c].building;
      build_done[c] = build_tick[c] && !on_city[UNIT_INDEX_BITS] &&
                      ((city_table[c].progress + 1'b1) >= build_turns(city_table[c].build_type));
    end
    for (int c = NUM_CITIES - 1; c >= 0; c--) begin  // backwards, so city 0 wins
      if (build_done[c] && free_slot[UNIT_INDEX_BITS]) begin
        spawn      = 1'b1;
        spawn_city = 1'(c);
      end
    end
  end

  // states
  always_ff @(posedge clk) begin
    if (rst) begin
      state          <= S_PLAY;
      current_player <= 1'b0;
      unit_selected  <= 1'b0;
      selected_unit  <= '0;
      for (int i = 0; i < MAX_UNITS; i++) unit_table[i] <= initial_unit(i);
      for (int c = 0; c < NUM_CITIES; c++) city_table[c] <= initial_city(c);
      build_menu      <= 1'b0;
      build_menu_type <= U_SPEARMAN;
      game_over       <= 1'b0;
      winner          <= 1'b0;
      cursor_x  <= P1_START_UNIT.x;
      cursor_y  <= P1_START_UNIT.y;
      last_jump <= UNIT_INDEX_BITS'(MAX_UNITS - 1);  // first flip starts at slot 0
    end else begin
      // a flip made while a unit is selected is simply lost, not remembered.
      case (state)
        S_PLAY: begin
          if (build_menu) begin
            // On your own city: left/right pick the unit, centre starts building
            if (press[BTN_LEFT]) build_menu_type <= build_menu_type - 2'd1;
            else if (press[BTN_RIGHT]) build_menu_type <= build_menu_type + 2'd1;
            else if (press[BTN_CENTER]) begin
              city_table[city_at_cursor[0]].building   <= 1'b1;
              city_table[city_at_cursor[0]].build_type <= build_menu_type;
              city_table[city_at_cursor[0]].progress   <= '0;
              build_menu                               <= 1'b0;
            end else if (press[BTN_UP] || press[BTN_DOWN]) begin
              build_menu <= 1'b0;  // up/down leaves without building
            end
          end else if (!unit_selected) begin  // cursor mode
            if (arrow_pressed) begin
              if (target_on_map) begin
                cursor_x <= target_x;
                cursor_y <= target_y;
              end
            end else if (press[BTN_CENTER]) begin
              if (unit_at_cursor[UNIT_INDEX_BITS]) begin
                // select own unit with moves left
                if (unit_table[unit_at_cursor[UNIT_INDEX_BITS-1:0]].player_owner == current_player &&
                    unit_table[unit_at_cursor[UNIT_INDEX_BITS-1:0]].moves_left != '0) begin
                  unit_selected <= 1'b1;
                  selected_unit <= unit_at_cursor[UNIT_INDEX_BITS-1:0];
                end
              end else if (cursor_on_own_city) begin
                // your own empty city: choose what to build
                build_menu      <= 1'b1;
                build_menu_type <= city_table[city_at_cursor[0]].build_type;
              end else if (!cursor_on_city) begin
                state <= S_END_TURN;  // empty tile: end turn
              end
              // enemy city: nothing, it has to be walked into
            end else if (jump && next_own_unit[UNIT_INDEX_BITS]) begin
              // SW0 flipped: move the cursor onto the next own unit 
              cursor_x  <= unit_table[next_own_unit[UNIT_INDEX_BITS-1:0]].x;
              cursor_y  <= unit_table[next_own_unit[UNIT_INDEX_BITS-1:0]].y;
              last_jump <= next_own_unit[UNIT_INDEX_BITS-1:0];
            end
          end else begin
            // unit selected
            if (press[BTN_CENTER]) begin
              unit_selected <= 1'b0;
            end else if (arrow_pressed && can_move) begin
              // move: unit and cursor step to the target
              unit_table[selected_unit].x          <= target_x;
              unit_table[selected_unit].y          <= target_y;
              unit_table[selected_unit].moves_left <= unit_table[selected_unit].moves_left - 1'b1;
              cursor_x                             <= target_x;
              cursor_y                             <= target_y;
              if (capturing) begin  // walking into an undefended enemy city takes it
                city_table[city_at_target[0]].owner    <= current_player;
                city_table[city_at_target[0]].building <= 1'b0;  // their work is lost
                city_table[city_at_target[0]].progress <= '0;
              end
              if (unit_table[selected_unit].moves_left == 3'd1) begin  // last move used
                unit_selected <= 1'b0;
                if (!other_units_can_move) state <= S_END_TURN;
              end
              if (wins_now) begin  // last city taken: the game is over
                unit_selected <= 1'b0;
                game_over     <= 1'b1;
                winner        <= current_player;
                state         <= S_GAME_OVER;
              end
            end else if (arrow_pressed && can_attack) begin
              // attack: nobody moves; a unit at 0 HP is removed
              if (unit_table[defender].hp <= ATTACK_DAMAGE) unit_table[defender] <= '0;
              else unit_table[defender].hp <= unit_table[defender].hp - ATTACK_DAMAGE;
              if (unit_table[selected_unit].hp <= attacker_damage) unit_table[selected_unit] <= '0;
              else begin
                unit_table[selected_unit].hp         <= unit_table[selected_unit].hp - attacker_damage;
                unit_table[selected_unit].moves_left <= '0;  // attack uses all moves
              end
              unit_selected <= 1'b0;
              if (!other_units_can_move) state <= S_END_TURN;
            end
            // blocked: nothing happens
          end
        end

        S_END_TURN: begin
          // switch player, refill their moves, cursor to their first unit
          current_player <= ~current_player;
          unit_selected  <= 1'b0;
          for (int i = 0; i < MAX_UNITS; i++) begin
            if (unit_table[i].in_use && unit_table[i].player_owner == ~current_player)
              unit_table[i].moves_left <= moves_per_turn(unit_table[i].unit_type);
          end
          // builds advance, and a finished unit appears in its city
          for (int c = 0; c < NUM_CITIES; c++) begin
            if (build_tick[c] && city_table[c].progress < build_turns(city_table[c].build_type))
              city_table[c].progress <= city_table[c].progress + 1'b1;
          end
          if (spawn) begin
            unit_table[free_slot[UNIT_INDEX_BITS-1:0]] <= new_unit(
                ~current_player, city_table[spawn_city].build_type,
                city_x(spawn_city), city_y(spawn_city));
            city_table[spawn_city].building <= 1'b0;
            city_table[spawn_city].progress <= '0;
          end
          cursor_x  <= next_player_start_x;
          cursor_y  <= next_player_start_y;
          last_jump <= UNIT_INDEX_BITS'(MAX_UNITS - 1);  // new player: start at slot 0
          state     <= S_PLAY;
        end

        S_GAME_OVER: begin
          state <= S_GAME_OVER;  // frozen; CPU RESET starts a new game
        end

        default: state <= S_PLAY;
      endcase
    end
  end

endmodule
