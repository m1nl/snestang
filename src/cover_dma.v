// Cover image DMA for the Nano 20K menu.
//
// Two modes, both fed from RV RAM (SDRAM) into the HDMI line buffer, which is idle while the
// menu overlay is on. The line buffer is used as a ring of 8 lines x 512 pixels:
// pix_addr = {row[2:0], x[8:0]}. Source rows are shown twice (2x2 pixels on screen).
//
//   single : one 360x232 image, 8 bit palette indices
//              base + 0x000 : 256 x 16 bit palette (RGB555, same bit order as the line buffer, LE)
//              base + 0x200 : 360 * 232 index bytes, row by row
//   grid   : 3 x 2 thumbnails of 112x72 pixels, 8 bit indices into ONE shared palette
//            (PAL6: base + 0x000 holds 6 palettes of 512 bytes, thumbnail n at base + 0xC00 + n * 0x1F80)
//              base + 0x000 : palette as above
//              base + 0x200 + n * 0x1F80 : thumbnail n (n = 3 * grid row + column), 112 bytes per row
//            thumbnail columns start at x = 6 + 118 * c, rows at y = 14 + 84 * r (source pixels)
//
// RV RAM is reached through the existing RV port: this module takes the port when it
// is idle and the soft CPU is not requesting, one 32 bit word at a time, and gives it
// back after every word.

module cover_dma #(
    parameter W = 360,
    parameter H = 232,
    parameter PAL6 = 0              // 1: every grid thumbnail has its own 256 colour palette (Primer 25K, SPK3 pack)
) (
    input             clk,                  // mclk
    input             resetn,

    input             en,                   // show cover
    input             grid,                 // 1 = thumbnail grid, 0 = single image (latched at reload)
    input             reload_tog,           // toggles to (re)load the image
    input      [22:0] base,                 // RV byte address of the image, word aligned

    // display position, from the pixel clock domain (asynchronous)
    input      [7:0]  disp_row,             // source row on screen
    input             disp_vact,            // 1 while the image area is being scanned

    output reg        ready,                // image can be shown (palette loaded, first rows fetched)
    output     [15:0] dbg,                  // status for the firmware: {row, en, fst, is_pal, pal_ok, ready, own}

    // line buffer write port
    output reg        pix_we,
    output reg [11:0] pix_addr,
    output reg [14:0] pix_data,

    // RV port arbitration
    input             rv_idle,              // RV state machine idle, nothing pending
    input             cpu_valid,            // soft CPU wants the port
    output reg        own,                  // DMA owns the port
    output reg        rv_valid_o,
    output reg [22:0] rv_addr_o,
    input             rv_ready,
    input      [31:0] rv_rdata
);

localparam WORDS_PER_ROW = W / 4;
localparam [8:0] ROW_BYTES = W;

// synchronise the display position
reg [7:0] row_s1, row_s2, row_use;
reg       vact_s1, vact_s2, vact_d;
always @(posedge clk) begin
    row_s1 <= disp_row;
    row_s2 <= row_s1;
    if (row_s1 == row_s2) row_use <= row_s2;
    vact_s1 <= disp_vact;
    vact_s2 <= vact_s1;
    vact_d  <= vact_s2;
end
wire [8:0] row_lim = vact_s2 ? ({1'b0, row_use} + 9'd7) : 9'd7;

// palette RAM
localparam PAL_AW = PAL6 ? 11 : 8;
(* syn_ramstyle = "block_ram" *) reg [14:0] pal [0:(1 << PAL_AW) - 1];
reg        pal_we;
reg [10:0] pal_wa;
reg [14:0] pal_wd;
reg [10:0] pal_ra;
reg [14:0] pal_q;
always @(posedge clk) begin
    if (pal_we) pal[pal_wa[PAL_AW-1:0]] <= pal_wd;
    pal_q <= pal[pal_ra[PAL_AW-1:0]];
end

// fetch state machine
localparam F_IDLE = 3'd0, F_REQ = 3'd1, F_WAIT = 3'd2, F_REL = 3'd3, F_SEG = 3'd4;
reg [2:0]  fst;
reg        pal_ok;                      // palette loaded
reg        reload_seen;
reg        frame_rst;
reg        is_pal;
reg        gl;                          // grid mode of the loaded image
reg  [9:0] wi;                          // word index inside palette or row segment
reg  [1:0] seg;                         // thumbnail column in grid mode
reg        sg_ok;                       // segment address valid
reg  [1:0] gs;                          // segment address calculation step
reg [22:0] ga, gb;
reg [22:0] seg_addr;
reg  [7:0] row;
reg [22:0] row_addr;                    // byte address of the current row (single mode)
reg [22:0] req_addr;
reg [31:0] rdat;

// grid geometry of the current row
wire b0 = row >= 8'd14 && row < 8'd86;
wire b1 = row >= 8'd98 && row < 8'd170;
wire in_band = b0 | b1;
wire [7:0] trow_w = b0 ? (row - 8'd14) : (row - 8'd98);
wire [3:0] thumb_n = (b1 ? 4'd3 : 4'd0) + {2'd0, seg};
wire [8:0] seg_x = (seg == 2'd0) ? 9'd6 : (seg == 2'd1) ? 9'd124 : 9'd242;

// pixel engine
reg        pbusy;
reg  [2:0] pk;
reg [31:0] pw;
reg  [9:0] pwi;
reg  [2:0] prow;
reg  [2:0] pn;                          // thumbnail whose palette the pixel engine reads
reg        ppal;
reg  [8:0] pxb;

assign dbg = {row, en, fst, is_pal, pal_ok, ready, own};

wire can_fetch = pal_ok && (row < H) && ({1'b0, row} <= row_lim);
wire [8:0] xpos = {pwi, 2'b00} + pxb + {6'd0, pk - 3'd2};

always @(posedge clk) begin
    if (!resetn) begin
        fst <= F_IDLE;
        reload_seen <= reload_tog;
        frame_rst <= 0;
        ready <= 0;
        pal_ok <= 0;
        own <= 0;
        rv_valid_o <= 0;
        pbusy <= 0;
        pix_we <= 0;
        pal_we <= 0;
        row <= 0;
        wi <= 0;
        seg <= 0;
        sg_ok <= 0;
        gl <= 0;
    end else begin
        pix_we <= 0;
        pal_we <= 0;
        if (vact_d && !vact_s2) frame_rst <= 1;     // image area finished: restart at row 0

        // ---- pixel engine: palette words and index words ----
        if (pbusy) begin
            pk <= pk + 3'd1;
            if (ppal) begin
                if (pk == 3'd0) begin
                    pal_we <= 1; pal_wa <= {pwi, 1'b0}; pal_wd <= pw[14:0];
                end else if (pk == 3'd1) begin
                    pal_we <= 1; pal_wa <= {pwi, 1'b1}; pal_wd <= pw[30:16];
                end else
                    pbusy <= 0;
            end else begin
                case (pk)
                3'd0: pal_ra <= {pn, pw[7:0]};
                3'd1: pal_ra <= {pn, pw[15:8]};
                3'd2: pal_ra <= {pn, pw[23:16]};
                3'd3: pal_ra <= {pn, pw[31:24]};
                default: ;
                endcase
                if (pk >= 3'd2) begin
                    pix_we   <= 1;
                    pix_addr <= {prow, xpos};
                    pix_data <= pal_q;
                end
                if (pk == 3'd5) pbusy <= 0;
            end
        end

        // ---- fetch state machine ----
        case (fst)
        F_IDLE: begin
            if (!en) begin
                ready <= 0;
                pal_ok <= 0;
            end else if (reload_seen != reload_tog) begin
                reload_seen <= reload_tog;
                ready <= 0;
                pal_ok <= 0;
                is_pal <= 1;
                gl <= grid;
                wi <= 0;
                seg <= 0;
                sg_ok <= 0;
                row <= 0;
                row_addr <= base + 23'h200;
                frame_rst <= 0;
                req_addr <= base;
                fst <= F_REQ;
            end else if (is_pal && !pal_ok) begin
                // continue palette load
                req_addr <= base + {11'd0, wi, 2'b00};
                fst <= F_REQ;
            end else if (frame_rst) begin
                row <= 0;
                wi <= 0;
                seg <= 0;
                sg_ok <= 0;
                row_addr <= base + 23'h200;
                frame_rst <= 0;
                ready <= pal_ok;               // rows 0..7 are fetched before the next frame starts
            end else if (can_fetch) begin
                is_pal <= 0;
                if (!gl) begin
                    req_addr <= row_addr + {11'd0, wi, 2'b00};
                    fst <= F_REQ;
                end else if (!in_band) begin
                    row <= row + 8'd1;          // nothing to fetch between the thumbnails
                end else if (!sg_ok) begin
                    gs <= 0;
                    fst <= F_SEG;
                end else begin
                    req_addr <= seg_addr + {11'd0, wi, 2'b00};
                    fst <= F_REQ;
                end
            end
        end

        // address of thumbnail n, row trow: base + 0x200 + n * 0x1F80 + trow * 112
        F_SEG: begin
            gs <= gs + 2'd1;
            case (gs)
            2'd0: begin
                ga <= ({19'd0, thumb_n} << 13) - ({19'd0, thumb_n} << 7);
                gb <= ({15'd0, trow_w} << 7) - ({15'd0, trow_w} << 4);
            end
            2'd1: ga <= ga + gb;
            default: begin
                seg_addr <= base + (PAL6 ? 23'hC00 : 23'h200) + ga;
                sg_ok <= 1;
                fst <= F_IDLE;
            end
            endcase
        end

        F_REQ: if (rv_idle && !cpu_valid) begin
            own <= 1;
            rv_valid_o <= 1;
            rv_addr_o <= req_addr;
            fst <= F_WAIT;
        end

        F_WAIT: if (rv_ready) begin
            rv_valid_o <= 0;
            rdat <= rv_rdata;
            fst <= F_REL;
        end

        F_REL: begin
            own <= 0;
            if (!pbusy) begin
                pbusy <= 1;
                pk <= 0;
                pw <= rdat;
                pwi <= wi;
                pn <= (PAL6 && gl) ? thumb_n[2:0] : 3'd0;
                prow <= row[2:0];
                ppal <= is_pal;
                pxb <= gl ? seg_x : 9'd0;
                if (is_pal) begin
                    if (wi == ((PAL6 && gl) ? 10'd767 : 10'd127)) begin
                        is_pal <= 0;
                        pal_ok <= 1;
                        wi <= 0;
                    end else
                        wi <= wi + 10'd1;
                end else if (gl) begin
                    if (wi == 10'd27) begin
                        wi <= 0;
                        sg_ok <= 0;
                        if (seg == 2'd2) begin
                            seg <= 0;
                            row <= row + 8'd1;
                        end else
                            seg <= seg + 2'd1;
                    end else
                        wi <= wi + 10'd1;
                end else begin
                    if (wi == WORDS_PER_ROW - 1) begin
                        wi <= 0;
                        row <= row + 8'd1;
                        row_addr <= row_addr + ROW_BYTES;
                    end else
                        wi <= wi + 10'd1;
                end
                fst <= F_IDLE;
            end
        end

        default: fst <= F_IDLE;
        endcase
    end
end

endmodule
