module drawcon
  import game_pkg::*;
(
  // current pixel, from vga_out
  input  logic [                10:0] draw_x,             // 0..1279
  input  logic [                 9:0] draw_y,             // 0..799
  // terrain lookup
  output logic [   MAP_ADDR_BITS-1:0] tile_terrain_addr,
  input  logic [    TERRAIN_BITS-1:0] tile_terrain,
  // sprite lookups
  output logic [SPRITE_ADDR_BITS-1:0] unit_sprite_addr,
  input  logic [      PIXEL_BITS-1:0] unit_sprite_pixel,
  output logic [SPRITE_ADDR_BITS-1:0] city_sprite_addr,
  input  logic [      PIXEL_BITS-1:0] city_sprite_pixel,
  // game state, from game_ctrl
  input  logic [      MAP_X_BITS-1:0] cursor_x,
  input  logic [      MAP_Y_BITS-1:0] cursor_y,
  input  logic                        current_player,
  input  logic                        unit_selected,
  input  logic [ UNIT_INDEX_BITS-1:0] selected_unit,
  input  unit  [       MAX_UNITS-1:0] unit_table,
  input  city  [      NUM_CITIES-1:0] city_table,
  input  logic                        build_menu,            // picking what to build
  input  logic [                 1:0] build_menu_type,
  input  logic                        game_over,
  input  logic                        winner,
  // pixel colour, to vga_out
  output logic [                 3:0] r,
  output logic [                 3:0] g,
  output logic [                 3:0] b
);

  localparam logic [11:0] WHITE = 12'hFFF;
  localparam logic [11:0] HP_LEFT = 12'h0F0;  // green: HP left
  localparam logic [11:0] HP_LOST = 12'h800;  // red: HP lost

  // Map area in the middle of the screen; black around it.
  // The offset is subtracted first: above or left of the map the subtraction
  // wraps to a large value, so one unsigned compare per axis covers both edges.
  localparam int MAP_PIXELS_X = PLAY_TILES_X << TILE_BITS;
  localparam int MAP_PIXELS_Y = PLAY_TILES_Y << TILE_BITS;
  logic on_map;
  logic [TILE_BITS+MAP_X_BITS-1:0] map_x;  // pixel position inside the map
  logic [TILE_BITS+MAP_Y_BITS-1:0] map_y;
  assign map_x  = (TILE_BITS + MAP_X_BITS)'(draw_x - 11'(MAP_LEFT));
  assign map_y  = (TILE_BITS + MAP_Y_BITS)'(draw_y - 10'(MAP_TOP));
  assign on_map = (map_x < (TILE_BITS + MAP_X_BITS)'(MAP_PIXELS_X)) &&
                  (map_y < (TILE_BITS + MAP_Y_BITS)'(MAP_PIXELS_Y));

  // Tile under the pixel, and the pixel's position inside it (0..63)
  logic [MAP_X_BITS-1:0] tile_x;
  logic [MAP_Y_BITS-1:0] tile_y;
  logic [TILE_BITS-1:0] x_in_tile, y_in_tile;
  assign tile_x            = map_x[TILE_BITS+:MAP_X_BITS];  // map_x[10:6]
  assign tile_y            = map_y[TILE_BITS+:MAP_Y_BITS];  // map_y[10:6]
  assign x_in_tile         = map_x[TILE_BITS-1:0];  // map_x[5:0]
  assign y_in_tile         = map_y[TILE_BITS-1:0];
  assign tile_terrain_addr = {tile_y, tile_x};

  // Background: terrain colour
  logic [3:0] bg_r, bg_g, bg_b;
  assign {bg_r, bg_g, bg_b} = terrain_color(tile_terrain);

  // What is on this tile
  logic [  UNIT_INDEX_BITS:0] unit_on_tile;  // {found, index}
  logic [UNIT_INDEX_BITS-1:0] unit_index;
  logic [1:0] city_on_tile;  // {found, number}
  logic city_here, cursor_here;
  logic city_owner;
  assign unit_on_tile = find_unit(unit_table, tile_x, tile_y);
  assign unit_index   = unit_on_tile[UNIT_INDEX_BITS-1:0];
  assign city_on_tile = find_city(tile_x, tile_y);
  assign city_here    = city_on_tile[1];
  assign city_owner   = city_table[city_on_tile[0]].owner;
  assign cursor_here  = (tile_x == cursor_x) && (tile_y == cursor_y);

  // Ghost: the unit this city is about to make, drawn dim inside it.
  // While the menu is open it follows the choice, otherwise the build running.
  logic       ghost_here;
  logic [1:0] ghost_type;
  assign ghost_here = city_here && !unit_on_tile[UNIT_INDEX_BITS] &&
                      ((build_menu && cursor_here) || city_table[city_on_tile[0]].building);
  assign ghost_type = (build_menu && cursor_here) ? build_menu_type
                                                  : city_table[city_on_tile[0]].build_type;

  // Sprite pixel: 16x16 sprite scaled to the tile, so drop the lowest SPRITE_SCALE bits
  logic [SPRITE_BITS-1:0] sprite_x, sprite_y;
  assign sprite_x         = x_in_tile[TILE_BITS-1-:SPRITE_BITS];  // x_in_tile[5:2]
  assign sprite_y         = y_in_tile[TILE_BITS-1-:SPRITE_BITS];
  // On a city tile no unit stands, so the ghost borrows the unit sprite port
  logic [1:0] drawn_unit_type;
  assign drawn_unit_type  = ghost_here ? ghost_type : unit_table[unit_index].unit_type;
  assign unit_sprite_addr = {drawn_unit_type, sprite_y, sprite_x};
  assign city_sprite_addr = {SPRITE_CITY, sprite_y, sprite_x};

  // HP bar: one row of sprite pixels, up to MAX_HP segments
  logic               on_hp_bar;
  logic [HP_BITS-1:0] hp_segment;  // 0..9
  assign on_hp_bar  = (y_in_tile >= TILE_BITS'(HP_BAR_TOP)) &&
                      (y_in_tile <  TILE_BITS'(HP_BAR_TOP + HP_BAR_HEIGHT)) &&
                      (x_in_tile >= TILE_BITS'(HP_BAR_LEFT)) &&
                      (x_in_tile <  TILE_BITS'(HP_BAR_LEFT + MAX_HP * HP_SEG_WIDTH));
  assign hp_segment = HP_BITS'((x_in_tile - TILE_BITS'(HP_BAR_LEFT)) >> SPRITE_SCALE);

  // Cursor: one sprite pixel wide frame at the tile edge
  logic on_cursor_frame;
  assign on_cursor_frame = (x_in_tile <  TILE_BITS'(CURSOR_WIDTH)) ||
                           (x_in_tile >= TILE_BITS'((1 << TILE_BITS) - CURSOR_WIDTH)) ||
                           (y_in_tile <  TILE_BITS'(CURSOR_WIDTH)) ||
                           (y_in_tile >= TILE_BITS'((1 << TILE_BITS) - CURSOR_WIDTH));

  // Half brightness
  function automatic logic [11:0] dim(input logic [11:0] c);
    return (c >> 1) & 12'h777;
  endfunction

  // Foreground, later layers on top (0 = nothing)
  logic [3:0] blk_r, blk_g, blk_b;
  logic [11:0] unit_owner_color;
  always_comb begin
    {blk_r, blk_g, blk_b} = 12'h000;
    // city, in the colour of whoever owns it now
    if (city_here && city_sprite_pixel != '0)
      {blk_r, blk_g, blk_b} = sprite_color(city_sprite_pixel, player_color(city_owner));
    // ghost of the unit being built, dim
    if (ghost_here && unit_sprite_pixel != '0)
      {blk_r, blk_g, blk_b} = dim(sprite_color(unit_sprite_pixel, player_color(city_owner)));
    // unit
    unit_owner_color = player_color(unit_table[unit_index].player_owner);
    if (unit_table[unit_index].player_owner == current_player && unit_table[unit_index].moves_left == '0)
      unit_owner_color = dim(unit_owner_color);  // no moves left
    if (unit_selected && selected_unit == unit_index) unit_owner_color = WHITE;  // selected: white
    if (unit_on_tile[UNIT_INDEX_BITS] && unit_sprite_pixel != '0)
      {blk_r, blk_g, blk_b} = sprite_color(unit_sprite_pixel, unit_owner_color);
    // HP bar: one segment per full HP; green if hp > k, else red
    if (unit_on_tile[UNIT_INDEX_BITS] && on_hp_bar && hp_segment < max_hp(unit_table[unit_index].unit_type))
      {blk_r, blk_g, blk_b} = (hp_segment < unit_table[unit_index].hp) ? HP_LEFT : HP_LOST;
    // same bar on a building city: turns done (green) out of turns needed (red)
    if (ghost_here && city_table[city_on_tile[0]].building && on_hp_bar &&
        hp_segment < HP_BITS'(build_turns(city_table[city_on_tile[0]].build_type)))
      {blk_r, blk_g, blk_b} = (hp_segment < HP_BITS'(city_table[city_on_tile[0]].progress))
                            ? HP_LEFT : HP_LOST;
    // cursor
    if (cursor_here && on_cursor_frame && !game_over)
      {blk_r, blk_g, blk_b} = player_color(current_player);
  end

  // Outside the map: black. Inside: foreground wins where it is non-zero.
  logic [11:0] tile_color;
  always_comb begin
    if ({blk_r, blk_g, blk_b} != 12'h000) tile_color = {blk_r, blk_g, blk_b};
    else tile_color = {bg_r, bg_g, bg_b};
    // Game over: everything fades but what is painted in the winner's colour
    if (game_over && tile_color != player_color(winner)) tile_color = dim(tile_color);
    if (!on_map) {r, g, b} = 12'h000;
    else {r, g, b} = tile_color;
  end

endmodule
