/* verilator lint_off UNUSEDPARAM */
package game_pkg;

  // Map geometry
  localparam int TILE_BITS = 6;  // tile = 64x64 pixels
  localparam int MAP_X_BITS = 5;  // stored map: 32 tiles wide
  localparam int MAP_Y_BITS = 5;  //             32 tiles high
  localparam int MAP_WIDTH = 1 << MAP_X_BITS;
  localparam int MAP_HEIGHT = 1 << MAP_Y_BITS;
  localparam int MAP_ADDR_BITS = MAP_X_BITS + MAP_Y_BITS;  // address = {tile_y, tile_x}


  // -------------------------------------------- TERRAIN --------------------------------------------
  // Terrain codes (inshala match scripts/gen_map.py)
  localparam int TERRAIN_BITS = 3;
  typedef enum logic [TERRAIN_BITS-1:0] {
    T_OCEAN    = 3'h0,
    T_GRASS    = 3'h1,
    T_PLAINS   = 3'h2,
    T_FOREST   = 3'h3,
    T_HILLS    = 3'h4,
    T_MOUNTAIN = 3'h5
  } terrain_e;

  // Terrain colour, 12-bit RGB
  function automatic logic [11:0] terrain_color(input logic [TERRAIN_BITS-1:0] t);
    case (t)
      T_OCEAN:    return 12'h15A;  // blue
      T_GRASS:    return 12'h4A3;  // green
      T_PLAINS:   return 12'hBB5;  // yellow green
      T_FOREST:   return 12'h262;  // dark green
      T_HILLS:    return 12'h864;  // brown
      T_MOUNTAIN: return 12'hAAA;  // grey
      default:    return 12'hF0F;  // broken map
    endcase
  endfunction

  // Unpassable tiles (ocean and mountain)
  function automatic logic is_walkable(input logic [TERRAIN_BITS-1:0] t);
    return (t != T_OCEAN) && (t != T_MOUNTAIN);
  endfunction

  // -------------------------------------------- MAP --------------------------------------------

  // Playable map: as many 64x64 tiles as fit on the 1280x800 screen
  localparam int PLAY_TILES_X = 1280 >> TILE_BITS;  // 20
  localparam int PLAY_TILES_Y = 800 >> TILE_BITS;  // 12

  // Map position on the 1280x800 screen: centred
  localparam int MAP_LEFT = (1280 - (PLAY_TILES_X << TILE_BITS)) / 2;  // 0
  localparam int MAP_TOP = (800 - (PLAY_TILES_Y << TILE_BITS)) / 2;  // 16

  // Player colors
  function automatic logic [11:0] player_color(input logic p);
    return p ? 12'h26F : 12'hE22;
  endfunction

  // Two cities at fixed places; city 0 starts as Player 1's, city 1 as Player 2's.
  // The place never changes, the owner does: a city can be captured.
  localparam int NUM_CITIES = 2;
  localparam logic [MAP_X_BITS-1:0] CITY_P1_X = 5'd3;
  localparam logic [MAP_Y_BITS-1:0] CITY_P1_Y = 5'd6;
  localparam logic [MAP_X_BITS-1:0] CITY_P2_X = 5'd16;
  localparam logic [MAP_Y_BITS-1:0] CITY_P2_Y = 5'd5;

  function automatic logic [MAP_X_BITS-1:0] city_x(input logic c);
    return c ? CITY_P2_X : CITY_P1_X;
  endfunction
  function automatic logic [MAP_Y_BITS-1:0] city_y(input logic c);
    return c ? CITY_P2_Y : CITY_P1_Y;
  endfunction

  // city on tile (qx, qy): returns {found, number}
  function automatic logic [1:0] find_city(input logic [MAP_X_BITS-1:0] qx,
                                           input logic [MAP_Y_BITS-1:0] qy);
    logic [1:0] r;
    r = '0;
    for (int c = NUM_CITIES - 1; c >= 0; c--) begin
      if (qx == city_x(1'(c)) && qy == city_y(1'(c))) r = {1'b1, 1'(c)};
    end
    return r;
  endfunction

  // -------------------------------------------- UNITS --------------------------------------------

  // Units: a table of MAX_UNITS slots; a slot is empty when in_use = 0
  localparam int MAX_UNITS = 16;
  localparam int UNIT_INDEX_BITS = 4;
  localparam int MOVES_BITS = 3;
  localparam int HP_BITS = 4;
  localparam logic [HP_BITS-1:0] MAX_HP = 4'd10;  // largest HP = HP bar length

  // Unit types
  localparam logic [1:0] U_SPEARMAN = 2'd0;
  localparam logic [1:0] U_ARCHER = 2'd1;
  localparam logic [1:0] U_CAVALRY = 2'd2;

  typedef struct packed {
    logic                  in_use;        // slot holds a unit
    logic                  player_owner;  // 0 = Player 1, 1 = Player 2
    logic [1:0]            unit_type;     // U_SPEARMAN / U_ARCHER / U_CAVALRY
    logic [MAP_X_BITS-1:0] x;
    logic [MAP_Y_BITS-1:0] y;
    logic [MOVES_BITS-1:0] moves_left;    // movement points left this turn
    logic [HP_BITS-1:0]    hp;            // hit points left
  } unit;

  // Fighting
  localparam logic [HP_BITS-1:0] ATTACK_DAMAGE = 4'd3;
  function automatic logic [HP_BITS-1:0] counter_damage(input logic [1:0] attacker);
    return (attacker == U_ARCHER) ? 4'd0 : 4'd1;  // archers attack from range
  endfunction

  // Full HP per unit type
  function automatic logic [HP_BITS-1:0] max_hp(input logic [1:0] t);
    return (t == U_ARCHER) ? 4'd6 : MAX_HP;
  endfunction

  // Movement points per turn
  function automatic logic [MOVES_BITS-1:0] moves_per_turn(input logic [1:0] t);
    return (t == U_CAVALRY) ? 3'd4 : 3'd2;
  endfunction

  // New unit with full HP and moves
  function automatic unit new_unit(input logic player_owner, input logic [1:0] unit_type,
                                   input logic [MAP_X_BITS-1:0] x, input logic [MAP_Y_BITS-1:0] y);
    unit n;
    n.in_use       = 1'b1;
    n.player_owner = player_owner;
    n.unit_type    = unit_type;
    n.x            = x;
    n.y            = y;
    n.moves_left   = moves_per_turn(unit_type);
    n.hp           = max_hp(unit_type);
    return n;
  endfunction

  // Units at reset
  function automatic unit initial_unit(input int i);
    case (i)
      0:       return new_unit(1'b0, U_SPEARMAN, CITY_P1_X + 5'd1, CITY_P1_Y);  // east of city
      1:       return new_unit(1'b0, U_ARCHER, CITY_P1_X, CITY_P1_Y - 5'd1);  // north
      2:       return new_unit(1'b0, U_CAVALRY, CITY_P1_X, CITY_P1_Y + 5'd1);  // south
      3:       return new_unit(1'b1, U_SPEARMAN, CITY_P2_X - 5'd1, CITY_P2_Y);  // west of city
      4:       return new_unit(1'b1, U_ARCHER, CITY_P2_X + 5'd1, CITY_P2_Y);  // east
      5:       return new_unit(1'b1, U_CAVALRY, CITY_P2_X, CITY_P2_Y + 5'd1);  // south
      default: return '0;
    endcase
  endfunction

  // unit on tile (qx, qy): returns {found, index}; lowest index wins
  function automatic logic [UNIT_INDEX_BITS:0] find_unit(
    input unit [MAX_UNITS-1:0] u, input logic [MAP_X_BITS-1:0] qx, input logic [MAP_Y_BITS-1:0] qy);
    logic [UNIT_INDEX_BITS:0] r;
    r = '0;
    for (int i = MAX_UNITS - 1; i >= 0; i--) begin
      if (u[i].in_use && u[i].x == qx && u[i].y == qy) r = {1'b1, UNIT_INDEX_BITS'(i)};
    end
    return r;
  endfunction

  // First empty slot: returns {found, index}
  function automatic logic [UNIT_INDEX_BITS:0] find_free_slot(input unit [MAX_UNITS-1:0] u);
    logic [UNIT_INDEX_BITS:0] r;
    r = '0;
    for (int i = MAX_UNITS - 1; i >= 0; i--) begin
      if (!u[i].in_use) r = {1'b1, UNIT_INDEX_BITS'(i)};
    end
    return r;
  endfunction

  // Next unit of 'player' after slot 'last', wrapping around: returns {found, index}
  function automatic logic [UNIT_INDEX_BITS:0] find_next_own_unit(
    input unit [MAX_UNITS-1:0] u, input logic player, input logic [UNIT_INDEX_BITS-1:0] last);
    logic [  UNIT_INDEX_BITS:0] r;
    logic [UNIT_INDEX_BITS-1:0] idx;
    r = '0;
    for (int k = MAX_UNITS; k >= 1; k--) begin  // backwards, so the nearest slot wins
      idx = last + UNIT_INDEX_BITS'(k);
      if (u[idx].in_use && u[idx].player_owner == player) r = {1'b1, idx};
    end
    return r;
  endfunction

  // -------------------------------------------- CITIES --------------------------------------------

  // A city builds one unit at a time. Pick a type, then its owner's turns are
  // counted until the unit is ready; it then appears on the city tile.
  localparam int BUILD_BITS = 3;  // progress counts 0..4

  // Turns a unit takes to build
  function automatic logic [BUILD_BITS-1:0] build_turns(input logic [1:0] t);
    case (t)
      U_SPEARMAN: return 3'd2;
      U_ARCHER:   return 3'd3;
      default:    return 3'd4;  // cavalry
    endcase
  endfunction

  typedef struct packed {
    logic                  owner;       // 0 = Player 1, 1 = Player 2
    logic                  building;    // a unit is on the way
    logic [1:0]            build_type;  // what is being built
    logic [BUILD_BITS-1:0] progress;    // owner's turns spent so far
  } city;

  // Cities at reset: city 0 is Player 1's, city 1 is Player 2's, neither building
  function automatic city initial_city(input int c);
    city n;
    n.owner      = (c == 0) ? 1'b0 : 1'b1;
    n.building   = 1'b0;
    n.build_type = U_SPEARMAN;
    n.progress   = '0;
    return n;
  endfunction

  // -------------------------------------------- SPRITES --------------------------------------------

  // Sprites: 16x16 pixels, drawn to fill a tile; one 4-bit palette index per pixel.
  // Sprite number = unit type (0-2); the city is sprite 3.
  localparam int SPRITE_BITS = 4;  // 16 pixels
  localparam int PIXEL_BITS = 4;
  localparam int NUM_SPRITES = 4;
  localparam int SPRITE_ADDR_BITS = 2 + 2 * SPRITE_BITS;  // {sprite, row, column}
  localparam logic [1:0] SPRITE_CITY = 2'd3;

  // One sprite pixel is 2^SPRITE_SCALE screen pixels (4x in a 64x64 tile);
  // everything drawn inside a tile is sized in sprite pixels and scales with it.
  localparam int SPRITE_SCALE = TILE_BITS - SPRITE_BITS;
  localparam int CURSOR_WIDTH = 1 << SPRITE_SCALE;  // cursor frame: the sprite's outer row
  localparam int HP_BAR_TOP = 14 << SPRITE_SCALE;  // HP bar: sprite row 14
  localparam int HP_BAR_HEIGHT = 1 << SPRITE_SCALE;
  localparam int HP_SEG_WIDTH = 1 << SPRITE_SCALE;  // one segment per HP
  localparam int HP_BAR_LEFT = 3 << SPRITE_SCALE;  // MAX_HP segments, centred in the tile

  // Palette (as in scripts/gen_sprites.py); 0 = transparent, 2/3 = owner colour
  function automatic logic [11:0] sprite_color(input logic [PIXEL_BITS-1:0] i, input logic [11:0] owner);
    case (i)
      4'h1:    return 12'h111;  // outline
      4'h2:    return owner;
      4'h3:    return (owner >> 1) & 12'h777;  // dark owner colour
      4'h4:    return 12'hFFF;  // white
      4'h5:    return 12'hFC9;  // skin
      4'h6:    return 12'h963;  // wood
      4'h7:    return 12'h631;  // dark wood
      4'h8:    return 12'hCCC;  // steel / stone
      4'h9:    return 12'h888;  // dark steel / stone
      default: return 12'h000;  // transparent
    endcase
  endfunction

  // -------------------------------------------- BUTTONS --------------------------------------------

  // Button positions in the press[] vector
  localparam int NUM_BUTTONS = 5;
  localparam int BTN_CENTER = 0;
  localparam int BTN_UP = 1;
  localparam int BTN_DOWN = 2;
  localparam int BTN_LEFT = 3;
  localparam int BTN_RIGHT = 4;

endpackage
/* verilator lint_on UNUSEDPARAM */
