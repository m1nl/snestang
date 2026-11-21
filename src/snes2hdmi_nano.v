// NES video and sound to HDMI converter
// nand2mario, 2022.9
// This is a special version for tang nano 20k as it uses less BRAM (4 vs the normal 8)
// Output is 480p (27 MHz pixel clock) so the picture can fill the screen with only 16 buffered lines.

`timescale 1ns / 1ps

module snes2hdmi #(
    parameter SNES_FREQ = 21_484_400,
    parameter PIXEL_FREQ = 27_000_000,
    parameter MENU_NINTENDO = 0         // 1: menu background #484848 (= text display background, shown
                                        // transparent over the cover), red selection frame
) (
	input clk,      // snes clock
	input resetn,
	input pixel_resetn,

    // snes video and audio signals
    input dotclk,
    input hblank,
    input vblank,
    input [14:0] rgb5,
    input [8:0] xs, // {x,dotclk}
    input [8:0] ys, // {field,y}

    input overlay,
    output [7:0] overlay_x,
    output [7:0] overlay_y,
    input [14:0] overlay_color,

    // cover image (menu): line buffer is written by cover_dma instead of the SNES
    input        cover_en,          // clk domain
    input        cover_ready,       // clk domain
    input        cover_grid,        // clk domain: thumbnail grid instead of one image
    input  [3:0] cover_sel,         // clk domain: selected thumbnail
    input  [3:0] cover_cnt,         // clk domain: games on the grid page, later cells are empty
    input        cov_we,
    input [11:0] cov_addr,
    input [14:0] cov_data,
    output reg [7:0] cov_row,       // clk_pixel domain: source row on screen
    output reg       cov_vact,      // clk_pixel domain: image area is being scanned

    input [15:0] audio_l,
    input [15:0] audio_r,
    input audio_ready,
    output audio_en,

    // frame-sync pause happens during snes_refresh
    input snes_refresh,

	// video clocks
	input clk_pixel,
	input clk_5x_pixel,

    output reg pause_snes_for_frame_sync,

    // output [7:0] led,

	// output signals
	output       tmds_clk_n,
	output       tmds_clk_p,
	output [2:0] tmds_d_n,
	output [2:0] tmds_d_p
);

    localparam FRAMEWIDTH = 720;        // 480p
    localparam FRAMEHEIGHT = 480;
    localparam TOTALWIDTH = 858;
    localparam TOTALHEIGHT = 525;
    // VIC 3 = 480p flagged 16:9, so the TV stretches the 720x480 picture over the whole panel.
    // Use VIC 2 (4:3) instead to get the correct SNES aspect ratio with black side bars.
    localparam VIDEOID = 3;
    localparam VIDEO_REFRESH = 59.94;   // 27.000 MHz pixel clock

    // The SNES image is scaled to IMG_W x IMG_H. SNES lines are produced at ~1.99 HDMI lines each, so
    // a taller image makes the SNES run further ahead of the display, and the 16-line buffer
    // only absorbs ~28 lines of lead. 464 (8 black lines top and bottom) leaves ~8 lines of margin.
    localparam IMG_W = FRAMEWIDTH;
    localparam IMG_H = 464;
    localparam IMG_Y0 = (FRAMEHEIGHT - IMG_H) / 2;

    // While the OSD menu is shown the picture is drawn at an exact 2x scale (512x448, centered). That
    // makes the 8x8 menu font about 30% smaller and gives it even pixels. The mode is latched once per
    // frame.
    localparam MENU_W = 512;
    localparam MENU_H = 448;
    reg [1:0] ovl_sync;
    reg menu_mode = 1'b0;
    wire [9:0] img_x0 = menu_mode ? (FRAMEWIDTH - MENU_W) / 2 : 10'd0;
    wire [9:0] img_w  = menu_mode ? MENU_W : IMG_W;
    wire [9:0] img_y0 = menu_mode ? (FRAMEHEIGHT - MENU_H) / 2 : IMG_Y0;
    wire [9:0] img_h  = menu_mode ? MENU_H : IMG_H;

    localparam AUDIO_BIT_WIDTH = 16;

    // video stuff
    wire [9:0] cy, frameHeight;
    wire [9:0] cx, frameWidth;

    //
    // BRAM line buffer for 16 lines. Each pixel is 5:5:5 RGB
    // Each BRAM block holds 4 lines. So 16 lines needs 4 blocks.
    //
    localparam BUF_WIDTH = 4;        // 2 ^ BUF_WIDTH lines
    localparam BUF_SIZE = 1 << BUF_WIDTH;
    reg [14:0] mem [0:BUF_SIZE*256-1];
    reg [11:0] mem_portA_addr;
    reg [14:0] mem_portA_wdata;
    reg mem_portA_we;
    wire [11:0] mem_portB_addr;
    reg [14:0] mem_portB_rdata;
    reg mem_writeto = 1'b0;     // current line we are writing to. we read from the other line

    // We need to do a bit of synchronization as the SNES and HDMI run on separate clocks and they
    // do not align perfectly.
    // - Let SNES execute a bit faster (0.5%) than the HDMI stack. This way we always have enough pixels.
    // - For each frame, we let the SNES run until the first line is rendered, and written to line buffer.
    //   Then we pause the SNES and wait (through pause_snes_for_frame_sync) for HDMI to catch up.
    // - Once HDMI started the frame, start SNES again.
    reg sync_done = 1'b0;
    reg hdmi_first_line;
    reg hdmi_first_line_r, hdmi_first_line_rr;
    reg pause_sync;     // pause for even number of cycles for PPU sdram access to stay in sync
    always @(posedge clk) begin
        if (pause_snes_for_frame_sync) pause_sync <= ~pause_sync;
        if (~sync_done) begin
            if (~pause_snes_for_frame_sync) begin
                if (ys[7:0] == 8'd2 && snes_refresh) begin      // halt SNES during snes dram refresh on line 2
                    pause_snes_for_frame_sync <= 1'b1;
                    pause_sync <= 0;
                end
            end else if (hdmi_first_line_rr && pause_sync) begin                 // HDMI frame start, now resume SNES
                pause_snes_for_frame_sync <= 1'b0;
                sync_done <= 1'b1;
            end
        end else
            pause_snes_for_frame_sync <= 1'b0;
        if (ys[7:0] == 8'd200) sync_done <= 1'b0;               // reset sync_done for next frame
    end
    always @(posedge clk_pixel) begin
        if (cy == img_y0 && cx >= 10'd64 && cx < 10'd164)      // first 100 pixels of first image line
            hdmi_first_line <= 1;
        else
            hdmi_first_line <= 0;
    end
    always @(posedge clk) begin
        hdmi_first_line_r <= hdmi_first_line;
        hdmi_first_line_rr <= hdmi_first_line_r;
    end

    // BRAM port A read/write
	always_ff @(posedge clk) begin
		if (mem_portA_we) begin
			mem[mem_portA_addr] <= mem_portA_wdata;
		end
	end

    // BRAM port B read
    always_ff @(posedge clk_pixel) begin
        mem_portB_rdata <= mem[mem_portB_addr];
    end

    integer j;
    initial begin
        // On power-up, fill line buffer with a gradient
        for (j = 0; j < 512; j=j+1) begin
            mem[j][14:10] = j;
            mem[j][9:5] = j;
            mem[j][4:0] = j;
        end
    end

    //
    // Data input
    //
    reg r_dotclk, r_vblank, r_hblank;
    always @(posedge clk) begin
        r_dotclk <= dotclk;
        r_vblank <= vblank;
        mem_portA_we <= 1'b0;
        if (cover_en & cover_ready) begin
            mem_portA_addr <= cov_addr;
            mem_portA_wdata <= cov_data;
            mem_portA_we <= cov_we;
        end else if (dotclk && ~r_dotclk && ~hblank && ~vblank && ys[7:0] < 224) begin       // on posedge of dotclk, read a pixel
            mem_portA_addr <= {ys[BUF_WIDTH-1:0], xs[8:1]};
            mem_portA_wdata <= rgb5;
            mem_portA_we <= 1'b1;
        end
    end

    always @(posedge clk) begin
        r_hblank <= hblank;
        if (hblank & ~r_hblank) begin       // flip active line on hblank
            mem_writeto <= ~mem_writeto;
        end
    end


    reg [31:0] audio_sample;
    reg [15:0] audio_sample_word [1:0];
    reg        audio_sample_ack;
    reg  [1:0] audio_sample_ack_d;

    // An integer divider cannot hit 48kHz: 74250000 / 48000 / 2 = 773.4375, and the
    // truncation leaves the stream running fast, which makes sinks drop a chunk of
    // audio every few seconds. A phase accumulator keeps the fractional part.
    localparam integer AUDIO_RATE = 48000;
    localparam integer AUDIO_ACC_WIDTH = $clog2(PIXEL_FREQ + AUDIO_RATE);

    localparam [AUDIO_ACC_WIDTH-1:0] AUDIO_INC = ((AUDIO_ACC_WIDTH*2)'(AUDIO_RATE) <<< AUDIO_ACC_WIDTH) / PIXEL_FREQ;

    reg [AUDIO_ACC_WIDTH-1:0] aclk_acc;
    reg                       clk_audio /* synthesis syn_keep=1 */;
    reg                       aclk_tick;

    always @(posedge clk_pixel) begin
        aclk_acc  <= aclk_acc + AUDIO_INC;
        clk_audio <= aclk_acc[AUDIO_ACC_WIDTH-1];                 // msb of the accumulator = 48kHz
        aclk_tick <= (clk_audio != aclk_acc[AUDIO_ACC_WIDTH-1]);  // high the cycle after each edge

        // The sample word must not change on the same clk_pixel edge that toggles
        // clk_audio: the hdmi module latches it on that very edge, so data and
        // clock would race and the captured word could pick up wrong bits, which
        // is audible as noisy samples. Updating one cycle later leaves the word
        // stable for a full audio half period before it is sampled.
        if (aclk_tick) begin
            {audio_sample_word[1], audio_sample_word[0]} <= audio_sample;
            audio_sample_ack <= ~audio_sample_ack;
        end
    end

    always @(posedge clk) begin
        audio_sample_ack_d <= {audio_sample_ack_d[0], audio_sample_ack};

        if (audio_sample_ack_d[0] != audio_sample_ack_d[1])
            audio_sample <= {audio_r, audio_l};
    end

    //
    // Video
    //
    // Fractional scaling: the SNES 256x224 image is stretched to IMG_W x IMG_H with Bresenham style
    // counters. The pipeline (BRAM read, rdata_d1, rgb register) has three cycles of latency so the x
    // address runs three pixels ahead of cx, and yy is advanced for the next line before the current one ends.
    reg [7:0] xx;                       // source pixel being fetched
    reg [7:0] yy;                       // source line
    reg [10:0] xcnt;
    reg [10:0] ycnt;                    // fractional scaling counters
    // Cover mode (menu with a cover image): the line buffer is a ring of 8 lines x 512 pixels filled by
    // cover_dma. The 360x232 image is shown at exact 2x (720x464), so every source pixel is fetched for
    // two clocks and every source row is shown for two lines.
    reg [1:0] cover_sync;
    reg       cover_mode = 1'b0;
    reg [1:0] grid_sync;
    reg       grid_mode = 1'b0;
    reg [3:0] sel_s1, sel_s2, cnt_s1, cnt_s2;
    reg [9:0] icx;                      // runs three pixel clocks ahead of cx, like xx
    reg [7:0] iy;
    reg       iph;
    wire [9:0] ix_nrow = (cy == TOTALHEIGHT-1) ? 10'd0 : cy + 10'd1;
    wire [8:0] ix = icx[9:1];
    assign mem_portB_addr = cover_mode ? {iy[2:0], ix} : {yy[BUF_WIDTH-1:0], xx};

    always @(posedge clk_pixel) begin
        cover_sync <= {cover_sync[0], cover_en & cover_ready};
        grid_sync <= {grid_sync[0], cover_grid};
        sel_s1 <= cover_sel; sel_s2 <= sel_s1;
        cnt_s1 <= cover_cnt; cnt_s2 <= cnt_s1;
        if (cx == 0 && cy == 0) begin cover_mode <= cover_sync[1]; grid_mode <= grid_sync[1]; end

        icx <= icx + 10'd1;
        if (cx == TOTALWIDTH-4) icx <= 0;
        if (cx == TOTALWIDTH-10) begin
            if (ix_nrow == IMG_Y0) begin
                iy <= 0;
                iph <= 0;
                cov_vact <= 1'b1;
                cov_row <= 0;
            end else if (ix_nrow > IMG_Y0 && ix_nrow < IMG_Y0 + IMG_H) begin
                if (iph) begin
                    iph <= 0;
                    iy <= iy + 8'd1;
                    cov_row <= iy + 8'd1;
                end else
                    iph <= 1;
            end else if (ix_nrow == IMG_Y0 + IMG_H)
                cov_vact <= 1'b0;
        end
    end

    assign overlay_x = xx;
    assign overlay_y = yy;

    wire [9:0] cy_next = (cx == TOTALWIDTH-1) ? ((cy == TOTALHEIGHT-1) ? 10'd0 : cy + 10'd1) : cy;
    wire [9:0] col_next = (cx == TOTALWIDTH-1) ? 10'd0 : cx + 10'd1;
    wire row_ok = cy_next >= img_y0 && cy_next < img_y0 + img_h;
    wire col_ok = col_next >= img_x0 && col_next < img_x0 + img_w;
    wire crow_ok = cy_next >= IMG_Y0 && cy_next < IMG_Y0 + IMG_H;
    wire ccol_ok = col_next < IMG_W;
    // thumbnail grid (source pixel coordinates, 2x on screen): 3 x 2 cells of 112x72, selected cell gets a white frame
    wire [8:0] gsx = col_next[9:1];
    wire [8:0] gsy = (cy_next - IMG_Y0) >> 1;
    wire gc0 = gsx >= 9'd6   && gsx < 9'd118;
    wire gc1 = gsx >= 9'd124 && gsx < 9'd236;
    wire gc2 = gsx >= 9'd242 && gsx < 9'd354;
    wire gr0 = gsy >= 9'd14 && gsy < 9'd86;
    wire gr1 = gsy >= 9'd98 && gsy < 9'd170;
    // cell n = 3 * row + column holds a game when n < cover_cnt
    wire [3:0] cell_n = (gr1 ? 4'd3 : 4'd0) + (gc1 ? 4'd1 : gc2 ? 4'd2 : 4'd0);
    wire in_cell = (gc0 | gc1 | gc2) & (gr0 | gr1) & crow_ok & (cell_n < cnt_s2);
    wire [8:0] fcx = (sel_s2[1:0] == 2'd0) ? 9'd6 : (sel_s2[1:0] == 2'd1) ? 9'd124 : 9'd242;
    wire [8:0] fcy = (sel_s2[3:2] == 2'd0) ? 9'd14 : 9'd98;
    wire sel_valid = sel_s2[1:0] != 2'd3 && sel_s2[3:2] < 2'd2;
    wire f_out = gsx + 9'd4 >= fcx && gsx < fcx + 9'd116 && gsy + 9'd4 >= fcy && gsy < fcy + 9'd76;
    wire f_in  = gsx >= fcx && gsx < fcx + 9'd112 && gsy >= fcy && gsy < fcy + 9'd72;
    wire in_frame = sel_valid & f_out & ~f_in & crow_ok;
    wire [9:0] x_rst = (img_x0 == 0) ? TOTALWIDTH-4 : img_x0 - 4;   // restart x three pixels before the line starts

    always @(posedge clk_pixel) begin
        ovl_sync <= {ovl_sync[0], overlay};
        if (cx == 0 && cy == 0) menu_mode <= ovl_sync[1];
    end

    always @(posedge clk_pixel) begin
        reg [10:0] xcnt_next;
        reg [10:0] ycnt_next;
        reg [9:0] nrow;
        xcnt_next = xcnt + 11'd256;
        ycnt_next = ycnt + 11'd224;
        nrow = (cy == TOTALHEIGHT-1) ? 10'd0 : cy + 10'd1;

        xchg <= 1'b0;
        if (cx == x_rst - 10'd2) begin           // make xx odd so textdisp sees a new pixel at the restart
            xx <= 8'd255;
        end else if (cx == x_rst) begin
            xx <= 0;
            xcnt <= 0;
            xchg <= 1'b1;
        end else begin
            xcnt <= xcnt_next;
            if (xcnt_next >= img_w) begin
                xcnt <= xcnt_next - img_w;
                xx <= xx + 1'b1;
                xchg <= 1'b1;
            end
        end

        if (cx == TOTALWIDTH-10) begin          // prepare the line for the next row
            if (nrow == img_y0) begin
                yy <= 0;
                ycnt <= 0;
            end else if (nrow > img_y0 && nrow < img_y0 + img_h) begin
                ycnt <= ycnt_next;
                if (ycnt_next >= img_h) begin
                    ycnt <= ycnt_next - img_h;
                    yy <= yy + 1'b1;
                end
            end
        end
    end

    // The OSD text renderer runs on a 67.5 MHz clock, so its colour output settles about 1.3 pixel
    // clocks after overlay_x changes and stays stable until the next change takes effect.
    // Capture it exactly two pixel clocks after each change of xx and hold it for the whole pixel.
    reg xchg, xchg_d1;
    reg [14:0] ov_hold;
    reg [14:0] rdata_d1;
    always @(posedge clk_pixel) begin
        xchg_d1 <= xchg;
        if (xchg_d1) ov_hold <= overlay_color;
        rdata_d1 <= mem_portB_rdata;
    end

    // menu colours: the text display background is the transparent colour over the cover image
    localparam [14:0] OV_BACK = MENU_NINTENDO ? 15'b01001_01001_01001 : 15'd0;
    localparam [23:0] MENU_BG = MENU_NINTENDO ? 24'h484848 : 24'h000000;
    localparam [23:0] MENU_SEL = MENU_NINTENDO ? 24'hE40058 : 24'hFFFFFF;

    // calc rgb value to hdmi (valid on the output one cycle after this register is loaded)
    reg [23:0] rgb;
    always @(posedge clk_pixel) begin
        if (cover_mode) begin
            // image underneath, menu text on top (menu text is never black)
            if (overlay && row_ok && col_ok && ov_hold != OV_BACK)
                rgb <= {ov_hold[4:0], 3'b0, ov_hold[9:5], 3'b0, ov_hold[14:10], 3'b0};
            else if (grid_mode && in_frame)
                rgb <= MENU_SEL;
            else if (grid_mode ? in_cell : (crow_ok && ccol_ok))
                rgb <= {rdata_d1[4:0], 3'b0, rdata_d1[9:5], 3'b0, rdata_d1[14:10], 3'b0};
            else
                rgb <= MENU_BG;
        end else if (row_ok && col_ok) begin
            if (overlay)
                rgb <= {ov_hold[4:0], 3'b0, ov_hold[9:5], 3'b0, ov_hold[14:10], 3'b0};
            else
                rgb <= {rdata_d1[4:0], 3'b0, rdata_d1[9:5], 3'b0, rdata_d1[14:10], 3'b0};
        end else
            rgb <= menu_mode ? MENU_BG : 24'h000000;
    end


    // HDMI output.
    logic[2:0] tmds;

    hdmi #( .VIDEO_ID_CODE(VIDEOID),
            .DVI_OUTPUT(0),
            .VIDEO_REFRESH_RATE(VIDEO_REFRESH),
            .IT_CONTENT(1),
            .AUDIO_RATE(AUDIO_RATE),
            .AUDIO_BIT_WIDTH(AUDIO_BIT_WIDTH),
            .START_X(0),
            .START_Y(0) )

    hdmi( .clk_pixel_x5(clk_5x_pixel),
          .clk_pixel(clk_pixel),
          .clk_audio(clk_audio),
          .rgb(rgb),
          .reset( ~pixel_resetn ),
          .audio_sample_word(audio_sample_word),
          .tmds(tmds),
          .tmds_clock(tmdsClk),
          .cx(cx),
          .cy(cy),
          .frame_width( frameWidth ),
          .frame_height( frameHeight ) );

    // Gowin LVDS output buffer
    ELVDS_OBUF tmds_bufds [3:0] (
        .I({clk_pixel, tmds}),
        .O({tmds_clk_p, tmds_d_p}),
        .OB({tmds_clk_n, tmds_d_n})
    );

endmodule
