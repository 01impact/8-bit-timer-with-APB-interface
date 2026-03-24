`timescale 1ps/1ps
// ===============================================================
// countdw_pause_countdw_pclk2
// ===============================================================
module countdw_pause_countdw_pclk2;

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
localparam [7:0] ADDR_TDR   = 8'h00;
localparam [7:0] ADDR_TCR   = 8'h01;
localparam [7:0] ADDR_TSR   = 8'h02;
localparam       TSR_UDF_BIT= 1;

localparam integer COUNT_PAUSE = 16;

integer start_int, N_underflow, RUN1, RUN2;
reg [7:0] start_val;
reg [7:0] tsr_after_pause, tsr_final;
integer pass_cnt, fail_cnt;

initial begin
  // Reset & init
  psel=0; penable=0; pwrite=0; paddr=0; pwdata=0;
  pass_cnt=0; fail_cnt=0;

  preset_n = 1'b0;
  repeat (8) @(posedge pclk);
  preset_n = 1'b1;

    // --------- Chọn giá trị bắt đầu ngẫu nhiên < 255 ----------
    start_int = $random;
    start_val = start_int[7:0];
    if (start_val == 8'hFF) start_val = 8'hFE; // đảm bảo < 255
    $display("[%0t] Start value (TDR) = 0x%0h (%0d)", $time, start_val, start_val);

    // --------- Clear TSR trước khi chạy --------
    apb_write(ADDR_TSR, 8'hFF);  

    // --------- Ghi TDR và LOAD + cấu hình đếm lên  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, DOWN=0, EN=1, CLK_SEL=0  -> 0b0001_0000 = 0x30
    apb_write(ADDR_TCR, 8'h10);          // chạy đếm xuống theo clk_in[0]=pclk×2


    // Số xung cần để tràn khi đếm lên
    N_underflow = start_val;
    RUN1 = N_underflow/2;             // chạy nửa chặng rồi pause
    if (RUN1 < 1) RUN1 = 1;
    RUN2 = (N_underflow - RUN1) + 2;  // phần còn lại 
    $display("[%0t] N_underflow=%0d  RUN1=%0d  PAUSE=%0d  RUN2~=%0d",
             $time, N_underflow, RUN1, COUNT_PAUSE, RUN2);

    // --------- RUN-1: chạy một đoạn rồi pause -------------------
    wait_clk_ena_pulses(RUN1);

    apb_write(ADDR_TCR, 8'h00);       // PAUSE (EN=0, DOWN=0, CLK_SEL=00)

    // Đợi qua thời gian pause (theo xung clk_ena để đồng nhất)
    wait_clk_ena_pulses(COUNT_PAUSE);

    // Kiểm tra sau pause: UDF phải = 0
    apb_read(ADDR_TSR, tsr_after_pause);
    if (tsr_after_pause[TSR_UDF_BIT] === 1'b0) begin
      $display("[%0t] [PAUSE] 1st RUN PASS: UDF=0 during pause (TSR=0x%02h)", $time, tsr_after_pause);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [PAUSE] 1st RUN FAIL: UDF=1 during pause (TSR=0x%02h)", $time, tsr_after_pause);
      fail_cnt = fail_cnt + 1;
    end

    // --------- RUN-2: resume & chờ undSerflow ---------------------
    apb_write(ADDR_TCR, 8'h10);     // [7]=0 LOAD, [5]=0 DOWN, [4]=1 EN, [1:0]=2'b00
    
    // Đồng bộ: chờ xung clk_ena đầu tiên sau resume
    wait_clk_ena_pulses(1);
 
    wait_clk_ena_pulses(RUN2 + 4);    
    apb_read(ADDR_TSR, tsr_final);
    apb_read(ADDR_TSR, tsr_final);
    if (tsr_final[TSR_UDF_BIT] === 1'b1) begin
      $display("[%0t] [RESUME] 2nd RUN PASS: UDF set after resume (TSR=0x%02h)", $time, tsr_final);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [RESUME] 2nd RUN FAIL: UDF not set after resume (TSR=0x%02h)", $time, tsr_final);
      fail_cnt = fail_cnt + 1;
    end

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
    $finish;
  end

endmodule