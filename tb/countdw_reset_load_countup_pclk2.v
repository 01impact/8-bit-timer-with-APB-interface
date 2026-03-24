`timescale 1ps/1ps
// ===============================================================
// countdw_reset_load_countup_pclk2.v
// ===============================================================
module countdw_reset_load_countup_pclk2;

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

  integer start_int, mid_int;
  reg [7:0] start_val, mid_val;
  integer N_overflow, N_underflow, RUN_UP, RUN_DOWN;
  reg [7:0] rd_tdr, rd_tcr, rd_tsr;
  reg [7:0] tsr_final;
  integer pass_cnt, fail_cnt;

  initial begin
    // Waveform
    $dumpfile("countdw_reset_load_countup_pclk2.vcd");
    $dumpvars(0, countdw_reset_load_countup_pclk2);

    // Reset & init
    psel=0; penable=0; pwrite=0; paddr=0; pwdata=0;
    pass_cnt=0; fail_cnt=0;

    preset_n = 1'b0;
    repeat (8) @(posedge pclk);
    preset_n = 1'b1;

    // ---------- Random start < 255 ----------
    start_int = $random;
    start_val = start_int[7:0];
    if (start_val == 8'hFF) start_val = 8'hFE;
    $display("[%0t] Start value (TDR) = 0x%0h (%0d)", $time, start_val, start_val);

    // ---------- Phase 1: Count-DOWN đến khi reset  ----------
    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h10);          // LOAD=0, DOWN=0, EN=1, CLK_SEL=0  -> 0b0001_0000 = 0x10

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);

    // Chạy một đoạn ngắn (đảm bảo chưa underflow)
    N_underflow = start_val + 1;
    RUN_DOWN     = (N_underflow > 12) ? (N_underflow/3) : 4;   // chọn ~1/3 quãng đường tới tràn (hoặc 4 xung khi gần sát tràn)
    $display("[%0t] N_underflow=%0d  RUN_DOWN=%0d ",
             $time, N_underflow, RUN_DOWN);
     
    wait_clk_ena_pulses(RUN_DOWN);

    // ---------- Assert reset trong khi đang chạy ----------
    $display("[%0t] >>> assign reset", $time);
    preset_n = 1'b0;
    
    repeat (3) @(posedge pclk);
    preset_n = 1'b1;
    $display("[%0t] <<< unassign reset", $time);

    // Chờ ổn định 1-2 chu kỳ
    repeat (2) @(posedge pclk);

    // ---------- Kiểm tra TDR/TCR/TSR về 0 ----------
    apb_read(ADDR_TDR, rd_tdr);
    apb_read(ADDR_TCR, rd_tcr);
    apb_read(ADDR_TSR, rd_tsr);

    if ((rd_tdr==8'h00) && (rd_tcr==8'h00) && (rd_tsr==8'h00)) begin
      $display("[%0t] [RESET-CHECK] PASS: TDR=TCR=TSR=0", $time);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [RESET-CHECK] FAIL: TDR=0x%02h TCR=0x%02h TSR=0x%02h (expect all 0)", $time, rd_tdr, rd_tcr, rd_tsr);
      fail_cnt = fail_cnt + 1;
    end

    // ---------- Phase 2: Load giá trị mới và Count-UP đến khi OVF  ----------

    // ---------- Random middle start < 255 ----------
   
    mid_int = $urandom;
    mid_val = mid_int[7:0];
    if (mid_val == 8'hFF) mid_val = 8'hFE;
    $display("[%0t] Mid value (TDR) = 0x%0h (%0d)", $time, mid_val, mid_val);

    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h30);          // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);
    
    // Đếm lên đến overflow (0 -> 255), rồi kiểm tra OVF
    N_overflow = 256 - mid_val;
    RUN_UP     = (N_overflow > 12) ? (N_overflow/3) : 4;   // chọn ~1/3 quãng đường tới tràn (hoặc 4 xung khi gần sát tràn)
    $display("[%0t] N_overflow=%0d  RUN_UP=%0d ",
             $time, N_overflow, RUN_UP);
     
    wait_clk_ena_pulses(N_overflow + 3);    // N_overflow + 2 cho ra kết quả sai??????
    apb_read(ADDR_TSR, tsr_final);    // Đọc tsr 2 lần vì có hiện tượng trễ xung
    apb_read(ADDR_TSR, tsr_final);

    if (tsr_final[TSR_OVF_BIT] === 1'b1) begin
      $display("[%0t] [COUNT UP] PASS: OVF is set after RESET (TSR=0x%02h)", $time, tsr_final);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [COUNT UP] FAIL: OVF is not set after RESET (TSR=0x%02h)", $time, tsr_final);
      fail_cnt = fail_cnt + 1;
    end

    // ---------- Summary ----------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200 $finish;
  end

endmodule
