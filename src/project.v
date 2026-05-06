/*
 * Tiny Tapeout VGA Flappy LIGHT Logo
 * Based on Uri Shaked's VGA example
 *
 * Controls:
 *   ui_in[0] = flap / start
 *   ui_in[1] = restart
 *   ui_in[2] = pause
 *   ui_in[3] = hard mode
 *   ui_in[4] = animated logo color
 *   ui_in[5] = show hitbox
 *   ui_in[6] = invert logo bitmap
 *   ui_in[7] = night background
 */

`default_nettype none

`define COLOR_WHITE 3'd7

module tt_um_Floppy_LIGHT (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

  // --------------------------------------------------------------------------
  // Controls
  // --------------------------------------------------------------------------
  wire btn_flap      = ui_in[0];
  wire btn_restart   = ui_in[1];
  wire cfg_pause     = ui_in[2];
  wire cfg_hard      = ui_in[3];
  wire cfg_color     = ui_in[4];
  wire cfg_hitbox    = ui_in[5];
  wire cfg_invert    = ui_in[6];
  wire cfg_night     = ui_in[7];

  // --------------------------------------------------------------------------
  // VGA signals
  // --------------------------------------------------------------------------
  wire hsync;
  wire vsync;
  wire video_active;
  wire [9:0] pix_x;
  wire [9:0] pix_y;

  reg [1:0] R;
  reg [1:0] G;
  reg [1:0] B;

  assign uo_out = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};

  wire _unused_ok = &{ena, uio_in};

  hvsync_generator vga_sync_gen (
      .clk(clk),
      .reset(~rst_n),
      .hsync(hsync),
      .vsync(vsync),
      .display_on(video_active),
      .hpos(pix_x),
      .vpos(pix_y)
  );

  // --------------------------------------------------------------------------
  // Frame tick
  // --------------------------------------------------------------------------
  reg [9:0] prev_y;
  wire frame_tick = (pix_y == 10'd0) && (prev_y != 10'd0);

  // --------------------------------------------------------------------------
  // Game constants
  // --------------------------------------------------------------------------
  localparam [9:0]  BIRD_X       = 10'd90;
  localparam [9:0]  BIRD_SIZE    = 10'd64;
  localparam [10:0] PIPE_W       = 11'd48;
  localparam [9:0]  GROUND_Y     = 10'd450;
  localparam [10:0] PIPE_SPACING = 11'd215;

  wire [10:0] pipe_speed = cfg_hard ? 11'd4 : 11'd3;
  wire [9:0]  gap_half   = cfg_hard ? 10'd65 : 10'd82;

  // --------------------------------------------------------------------------
  // Game state
  // --------------------------------------------------------------------------
  reg signed [10:0] bird_y;
  reg signed [6:0]  bird_v;

  reg [10:0] pipe0_x;
  reg [10:0] pipe1_x;
  reg [10:0] pipe2_x;

  reg [9:0] gap0_c;
  reg [9:0] gap1_c;
  reg [9:0] gap2_c;

  reg scored0;
  reg scored1;
  reg scored2;

  reg [3:0] score;
  reg game_over;
  reg game_started;
  reg [2:0] color_index;
  reg [7:0] lfsr;

  // --------------------------------------------------------------------------
  // Input edge handling
  // --------------------------------------------------------------------------
  reg flap_d;
  reg restart_d;
  reg flap_req;
  reg restart_req;

  wire flap_edge    = btn_flap    && !flap_d;
  wire restart_edge = btn_restart && !restart_d;

  // --------------------------------------------------------------------------
  // Width-safe helper wires
  // --------------------------------------------------------------------------
  wire [9:0] bird_y_u    = bird_y[9:0];
  wire [9:0] bird_bottom = bird_y_u + BIRD_SIZE;
  wire [9:0] bird_right  = BIRD_X + BIRD_SIZE;

  wire [10:0] bird_x_11      = {1'b0, BIRD_X};
  wire [10:0] bird_right_11  = {1'b0, bird_right};
  wire [10:0] pix_x_11       = {1'b0, pix_x};

  wire signed [10:0] bird_v_11 = {{4{bird_v[6]}}, bird_v};

  wire [9:0] score_bar_width = {2'b00, score, 4'b0000};

  wire [9:0] gap0_top = gap0_c - gap_half;
  wire [9:0] gap0_bot = gap0_c + gap_half;
  wire [9:0] gap1_top = gap1_c - gap_half;
  wire [9:0] gap1_bot = gap1_c + gap_half;
  wire [9:0] gap2_top = gap2_c - gap_half;
  wire [9:0] gap2_bot = gap2_c + gap_half;

  wire pipe0_overlap = (bird_x_11 < pipe0_x + PIPE_W) && (bird_right_11 > pipe0_x);
  wire pipe1_overlap = (bird_x_11 < pipe1_x + PIPE_W) && (bird_right_11 > pipe1_x);
  wire pipe2_overlap = (bird_x_11 < pipe2_x + PIPE_W) && (bird_right_11 > pipe2_x);

  wire pipe0_hit = pipe0_overlap && ((bird_y_u < gap0_top) || (bird_bottom > gap0_bot));
  wire pipe1_hit = pipe1_overlap && ((bird_y_u < gap1_top) || (bird_bottom > gap1_bot));
  wire pipe2_hit = pipe2_overlap && ((bird_y_u < gap2_top) || (bird_bottom > gap2_bot));

  wire bound_hit = (bird_y <= 11'sd0) || (bird_bottom >= GROUND_Y);
  wire collision_now = game_started && (bound_hit || pipe0_hit || pipe1_hit || pipe2_hit);

  // Status/debug outputs on bidirectional pins.
  assign uio_out = {cfg_hard, cfg_pause, collision_now, game_over, score};
  assign uio_oe  = 8'hff;

  // --------------------------------------------------------------------------
  // Logo ROM
  // --------------------------------------------------------------------------
  wire inside_bird = (pix_x >= BIRD_X) &&
                     (pix_x < BIRD_X + BIRD_SIZE) &&
                     (pix_y >= bird_y_u) &&
                     (pix_y < bird_y_u + BIRD_SIZE);

  wire [5:0] bird_rel_x = pix_x[5:0] - BIRD_X[5:0];
  wire [5:0] bird_rel_y = pix_y[5:0] - bird_y_u[5:0];

  wire [6:0] logo_x = {bird_rel_x, 1'b0};
  wire [6:0] logo_y = {bird_rel_y, 1'b0};

  wire logo_pixel_raw;
  wire logo_pixel = logo_pixel_raw ^ cfg_invert;

  bitmap_rom rom1 (
      .x(logo_x),
      .y(logo_y),
      .pixel(logo_pixel_raw)
  );

  wire [5:0] logo_color;

  palette palette_inst (
      .color_index(cfg_color ? color_index : `COLOR_WHITE),
      .rrggbb(logo_color)
  );

  // --------------------------------------------------------------------------
  // Drawing helpers
  // --------------------------------------------------------------------------
  wire pipe0_pix = (pix_x_11 >= pipe0_x) && (pix_x_11 < pipe0_x + PIPE_W) &&
                   ((pix_y < gap0_top) || ((pix_y > gap0_bot) && (pix_y < GROUND_Y)));

  wire pipe1_pix = (pix_x_11 >= pipe1_x) && (pix_x_11 < pipe1_x + PIPE_W) &&
                   ((pix_y < gap1_top) || ((pix_y > gap1_bot) && (pix_y < GROUND_Y)));

  wire pipe2_pix = (pix_x_11 >= pipe2_x) && (pix_x_11 < pipe2_x + PIPE_W) &&
                   ((pix_y < gap2_top) || ((pix_y > gap2_bot) && (pix_y < GROUND_Y)));

  wire pipe_pix = pipe0_pix || pipe1_pix || pipe2_pix;

  wire ground_pix = (pix_y >= GROUND_Y);

  wire score_pix = (pix_y >= 10'd8) && (pix_y < 10'd18) &&
                   (pix_x >= 10'd8) && (pix_x < 10'd8 + score_bar_width);

  wire hitbox_pix = cfg_hitbox && inside_bird &&
                    ((pix_x == BIRD_X) || (pix_x == BIRD_X + BIRD_SIZE - 10'd1) ||
                     (pix_y == bird_y_u) || (pix_y == bird_y_u + BIRD_SIZE - 10'd1));

  wire ready_pix = !game_started && !game_over &&
                   (pix_x >= 10'd185) && (pix_x < 10'd455) &&
                   (pix_y >= 10'd205) && (pix_y < 10'd275);

  wire gameover_pix = game_over &&
                      (pix_x >= 10'd170) && (pix_x < 10'd470) &&
                      (pix_y >= 10'd205) && (pix_y < 10'd275);

  wire pause_pix = cfg_pause &&
                   (pix_x >= 10'd604) && (pix_x < 10'd632) &&
                   (pix_y >= 10'd8)   && (pix_y < 10'd36);

  // --------------------------------------------------------------------------
  // RGB output
  // --------------------------------------------------------------------------
  always @(posedge clk) begin
    if (!rst_n) begin
      R <= 2'b00;
      G <= 2'b00;
      B <= 2'b00;
    end else begin
      R <= 2'b00;
      G <= 2'b00;
      B <= 2'b00;

      if (video_active) begin
        R <= 2'b00;
        G <= cfg_night ? 2'b00 : 2'b01;
        B <= cfg_night ? 2'b01 : 2'b10;

        if (ground_pix) begin
          R <= 2'b10;
          G <= 2'b01;
          B <= 2'b00;
        end

        if (pipe_pix) begin
          R <= 2'b00;
          G <= 2'b11;
          B <= 2'b00;
        end

        if (score_pix) begin
          R <= 2'b11;
          G <= 2'b11;
          B <= 2'b00;
        end

        if (inside_bird && logo_pixel) begin
          R <= logo_color[5:4];
          G <= logo_color[3:2];
          B <= logo_color[1:0];
        end

        if (hitbox_pix) begin
          R <= 2'b11;
          G <= 2'b00;
          B <= 2'b00;
        end

        if (ready_pix) begin
          R <= 2'b00;
          G <= 2'b11;
          B <= 2'b11;
        end

        if (gameover_pix) begin
          R <= 2'b11;
          G <= 2'b00;
          B <= 2'b00;
        end

        if (pause_pix) begin
          R <= 2'b11;
          G <= 2'b11;
          B <= 2'b11;
        end
      end
    end
  end

  // --------------------------------------------------------------------------
  // Game logic
  // --------------------------------------------------------------------------
  always @(posedge clk) begin
    if (!rst_n) begin
      prev_y       <= 10'd0;
      flap_d       <= 1'b0;
      restart_d    <= 1'b0;
      flap_req     <= 1'b0;
      restart_req  <= 1'b0;
      bird_y       <= 11'sd208;
      bird_v       <= 7'sd0;
      pipe0_x      <= 11'd640;
      pipe1_x      <= 11'd855;
      pipe2_x      <= 11'd1070;
      gap0_c       <= 10'd220;
      gap1_c       <= 10'd280;
      gap2_c       <= 10'd180;
      scored0      <= 1'b0;
      scored1      <= 1'b0;
      scored2      <= 1'b0;
      score        <= 4'd0;
      game_over    <= 1'b0;
      game_started <= 1'b0;
      color_index  <= 3'd0;
      lfsr         <= 8'h5a;
    end else begin
      prev_y    <= pix_y;
      flap_d    <= btn_flap;
      restart_d <= btn_restart;

      if (flap_edge) begin
        flap_req <= 1'b1;
      end

      if (restart_edge) begin
        restart_req <= 1'b1;
      end

      if (restart_req) begin
        bird_y       <= 11'sd208;
        bird_v       <= 7'sd0;
        pipe0_x      <= 11'd640;
        pipe1_x      <= 11'd855;
        pipe2_x      <= 11'd1070;
        gap0_c       <= 10'd220;
        gap1_c       <= 10'd280;
        gap2_c       <= 10'd180;
        scored0      <= 1'b0;
        scored1      <= 1'b0;
        scored2      <= 1'b0;
        score        <= 4'd0;
        game_over    <= 1'b0;
        game_started <= 1'b0;
        color_index  <= 3'd0;
        lfsr         <= 8'h5a;
        flap_req     <= 1'b0;
        restart_req  <= 1'b0;
      end else if (frame_tick && !cfg_pause) begin
        lfsr <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};

        if (!game_over) begin
          if (!game_started) begin
            bird_y <= 11'sd208;
            bird_v <= 7'sd0;

            if (flap_req) begin
              game_started <= 1'b1;
              bird_v       <= -7'sd9;
              bird_y       <= 11'sd199;
              flap_req     <= 1'b0;
              color_index  <= color_index + 3'd1;
            end
          end else begin
            if (flap_req) begin
              bird_v      <= -7'sd9;
              bird_y      <= bird_y - 11'sd9;
              flap_req    <= 1'b0;
              color_index <= color_index + 3'd1;
            end else begin
              if (bird_v < 7'sd7) begin
                bird_v <= bird_v + 7'sd1;
              end

              bird_y <= bird_y + bird_v_11;
            end

            if (pipe0_x <= pipe_speed) begin
              pipe0_x <= pipe2_x + PIPE_SPACING;
              gap0_c  <= 10'd120 + {2'b00, lfsr};
              scored0 <= 1'b0;
            end else begin
              pipe0_x <= pipe0_x - pipe_speed;
            end

            if (pipe1_x <= pipe_speed) begin
              pipe1_x <= pipe0_x + PIPE_SPACING;
              gap1_c  <= 10'd120 + {2'b00, lfsr[6:0], 1'b0};
              scored1 <= 1'b0;
            end else begin
              pipe1_x <= pipe1_x - pipe_speed;
            end

            if (pipe2_x <= pipe_speed) begin
              pipe2_x <= pipe1_x + PIPE_SPACING;
              gap2_c  <= 10'd120 + {2'b00, lfsr};
              scored2 <= 1'b0;
            end else begin
              pipe2_x <= pipe2_x - pipe_speed;
            end

            if (!scored0 && (pipe0_x + PIPE_W <= bird_x_11)) begin
              scored0     <= 1'b1;
              score       <= score + 4'd1;
              color_index <= color_index + 3'd1;
            end

            if (!scored1 && (pipe1_x + PIPE_W <= bird_x_11)) begin
              scored1     <= 1'b1;
              score       <= score + 4'd1;
              color_index <= color_index + 3'd1;
            end

            if (!scored2 && (pipe2_x + PIPE_W <= bird_x_11)) begin
              scored2     <= 1'b1;
              score       <= score + 4'd1;
              color_index <= color_index + 3'd1;
            end

            if (collision_now) begin
              game_over <= 1'b1;
              flap_req  <= 1'b0;
            end
          end
        end
      end
    end
  end

endmodule


// ============================================================================
// VGA sync generator
// ============================================================================
module hvsync_generator (
    input  wire       clk,
    input  wire       reset,
    output wire       hsync,
    output wire       vsync,
    output wire       display_on,
    output reg  [9:0] hpos,
    output reg  [9:0] vpos
);

  localparam H_DISPLAY = 10'd640;
  localparam H_FRONT   = 10'd16;
  localparam H_SYNC    = 10'd96;
  localparam H_TOTAL   = 10'd800;

  localparam V_DISPLAY = 10'd480;
  localparam V_FRONT   = 10'd10;
  localparam V_SYNC    = 10'd2;
  localparam V_TOTAL   = 10'd525;

  always @(posedge clk) begin
    if (reset) begin
      hpos <= 10'd0;
      vpos <= 10'd0;
    end else begin
      if (hpos == H_TOTAL - 10'd1) begin
        hpos <= 10'd0;

        if (vpos == V_TOTAL - 10'd1) begin
          vpos <= 10'd0;
        end else begin
          vpos <= vpos + 10'd1;
        end
      end else begin
        hpos <= hpos + 10'd1;
      end
    end
  end

  assign display_on = (hpos < H_DISPLAY) && (vpos < V_DISPLAY);

  assign hsync = ~((hpos >= H_DISPLAY + H_FRONT) &&
                   (hpos <  H_DISPLAY + H_FRONT + H_SYNC));

  assign vsync = ~((vpos >= V_DISPLAY + V_FRONT) &&
                   (vpos <  V_DISPLAY + V_FRONT + V_SYNC));

endmodule


// ============================================================================
// Simple 128x128 bitmap ROM placeholder
// Output is 1 bit: pixel on/off.
// Replace the internals with your real logo if needed.
// ============================================================================
module bitmap_rom (
    input  wire [6:0] x,
    input  wire [6:0] y,
    output reg        pixel
);

  always @(*) begin
    pixel = 1'b0;

    // Border
    if (x == 7'd0 || x == 7'd127 || y == 7'd0 || y == 7'd127) begin
      pixel = 1'b1;
    end

    // Main block
    else if ((x > 7'd18) && (x < 7'd110) && (y > 7'd42) && (y < 7'd86)) begin
      pixel = 1'b1;
    end

    // Diagonal highlight
    else if (x == y) begin
      pixel = 1'b1;
    end

    // Small detail
    else if ((x > 7'd82) && (x < 7'd92) && (y > 7'd54) && (y < 7'd64)) begin
      pixel = 1'b1;
    end
  end

endmodule


// ============================================================================
// 3-bit index to 6-bit RR GG BB palette
// ============================================================================
module palette (
    input  wire [2:0] color_index,
    output reg  [5:0] rrggbb
);

  always @(*) begin
    case (color_index)
      3'd0: rrggbb = 6'b000000; // black
      3'd1: rrggbb = 6'b000011; // blue
      3'd2: rrggbb = 6'b001100; // green
      3'd3: rrggbb = 6'b001111; // cyan
      3'd4: rrggbb = 6'b110000; // red
      3'd5: rrggbb = 6'b110011; // magenta
      3'd6: rrggbb = 6'b111100; // yellow
      3'd7: rrggbb = 6'b111111; // white
      default: rrggbb = 6'b000000;
    endcase
  end

endmodule

`default_nettype wire
