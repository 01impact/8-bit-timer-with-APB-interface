`timescale 1ps/1ps
// ===============================================================
// fake_underflow.v
// ===============================================================
module fake_underflow;

  localparam ADDR_WIDTH = 8;
  localparam DATA_WIDTH = 8;

  reg                      pclk;
  reg                      preset_n;
  reg                      pwrite;
  reg                      psel;
  reg                      penable;
  reg  [ADDR_WIDTH-1:0]    paddr;
  reg  [DATA_WIDTH-1:0]    pwdata;
  wire [DATA_WIDTH-1:0]    prdata;
  wire                     pready;
  wire                     pslverr;

parameter integer TIME = 10;
localparam  D0     = (TIME  > 0) ? TIME    : 1; // ×2  
localparam  D1     = (TIME*2 > 0) ? TIME*2 : 1; // ×4
localparam  D2     = (TIME*4 > 0) ? TIME*4 : 1; // ×8
localparam  D3     = (TIME*8 > 0) ? TIME*8 : 1; // ×16

// ---- Tín hiệu clock  ----
reg clk_in0, clk_in1, clk_in2, clk_in3;
wire [3:0] clk_in = {clk_in3, clk_in2, clk_in1, clk_in0};

initial begin
  pclk = 1'b1;
  forever #(TIME/2) pclk = ~pclk;       // pclk period = TIME
end

initial begin
  clk_in0 = 1'b1;                       // pclk × 2
  forever #(D0) clk_in0 = ~clk_in0;
end

initial begin
  clk_in1 = 1'b1;                       // pclk × 4
  forever #(D1) clk_in1 = ~clk_in1;
end

initial begin
  clk_in2 = 1'b1;                       // pclk × 8
  forever #(D2) clk_in2 = ~clk_in2;
end

initial begin
  clk_in3 = 1'b1;                       // pclk × 16
  forever #(D3) clk_in3 = ~clk_in3;
end 

  // ---------------- DUT ----------------------------
  top_module dut (
      .clk     (pclk),
      .clk_in  (clk_in),
      .rst_n   (preset_n),
      .psel    (psel),
      .penable (penable),
      .pwrite  (pwrite),
      .paddr   (paddr),
      .pwdata  (pwdata),
      .prdata  (prdata),
      .pready  (pready),
      .pslverr (pslverr)
  );

  // ---------------- APB tasks ----------------------
  task apb_read;
    input  [ADDR_WIDTH-1:0] addr;
    output [DATA_WIDTH-1:0] data_out;
    begin
      psel    = 0;  penable = 0;  pwrite  = 0;
      paddr   = {ADDR_WIDTH{1'bx}};
      pwdata  = {DATA_WIDTH{1'bx}};

      @(posedge pclk);
      psel    = 1;
      pwrite  = 0;
      paddr   = addr;

      @(posedge pclk);
      penable = 1;

      wait (pready == 1'b1);

      data_out = prdata;

      @(posedge pclk);
      psel    = 0;
      penable = 0;
      pwrite  = 0;
      paddr   = {ADDR_WIDTH{1'bx}};
      pwdata  = {DATA_WIDTH{1'bx}};
    end
  endtask

  task apb_write;
    input [ADDR_WIDTH-1:0] addr;
    input [DATA_WIDTH-1:0] data_in;
    begin
      psel    = 0;  penable = 0;  pwrite  = 0;
      paddr   = {ADDR_WIDTH{1'bx}};
      pwdata  = {DATA_WIDTH{1'bx}};

      @(posedge pclk);
      psel    = 1;
      pwrite  = 1;
      paddr   = addr;
      pwdata  = data_in;

      @(posedge pclk);
      penable = 1;

      wait (pready == 1'b1);

      @(posedge pclk);
      psel    = 0;
      penable = 0;
      pwrite  = 0;
      paddr   = {ADDR_WIDTH{1'bx}};
      pwdata  = {DATA_WIDTH{1'bx}};
      if (pslverr)
        $display("[%0t] WRITE 0x%02h to address 0x%02h (PSLVERR=1)", $time, data_in[7:0], addr[7:0]);
      else
        $display("[%0t] WRITE 0x%02h to address 0x%02h ", $time, data_in[7:0], addr[7:0]);
    end
  endtask

  // Đợi N xung clk_ena (xung 1 chu kỳ pclk tại mỗi cạnh lên của kênh đã chọn)
  task wait_clk_ena_pulses;
    input integer N;
    integer cnt;
    begin
      cnt = 0;
      while (cnt < N) begin
        @(posedge pclk);
        if (dut.u_clock_selection.clk_ena === 1'b1)
          cnt = cnt + 1;
      end
    end
  endtask

  // ---------------- Test sequence -----------------
  localparam [7:0] ADDR_TDR    = 8'h00;
  localparam [7:0] ADDR_TCR    = 8'h01;
  localparam [7:0] ADDR_TSR    = 8'h02;

  localparam       TSR_OVF_BIT = 0;     // OVF
  localparam       TSR_UDF_BIT = 1;     // UDF
  
  reg [7:0] rd_tsr;

  initial begin
    // Waveform
    $dumpfile("fake_underflow.vcd"); 
    $dumpvars(0, fake_underflow);

    // Reset & init
    psel=0; penable=0; pwrite=0; paddr=0; pwdata=0;

    preset_n = 1'b0;
    repeat (8) @(posedge pclk);
    preset_n = 1'b1;

    // Timer disabled, chọn pclk×2
    apb_write(ADDR_TSR, 8'hFF);       // clear flags
    apb_write(ADDR_TCR, 8'h00);       // EN=0, DOWN=0, clk_sel=00

    // LOAD 0 vào TCNT
    apb_write(ADDR_TDR, 8'h00);
    apb_write(ADDR_TCR, 8'h80);       // LOAD pulse
    apb_write(ADDR_TCR, 8'h00);       // LOAD off, vẫn EN=0

    // LOAD 255 vào TCNT (vẫn EN=0)
    apb_write(ADDR_TDR, 8'hFF);
    apb_write(ADDR_TCR, 8'h80);       // LOAD pulse
    apb_write(ADDR_TCR, 8'h00);       // LOAD off, EN=0

    // Đọc TSR và kiểm UDF phải = 0 (không được “fake underflow”)
    apb_read(ADDR_TSR, rd_tsr);
    apb_read(ADDR_TSR, rd_tsr);
    if (rd_tsr[TSR_UDF_BIT] === 1'b0)
      $display("[%0t] FAKE_UNDERFLOW PASS: UDF=0 (TSR=0x%02h)", $time, rd_tsr);
    else
      $display("[%0t] FAKE_UNDERFLOW FAIL: UDF=1 (TSR=0x%02h)", $time, rd_tsr);

    #200 $finish;
  end
endmodule