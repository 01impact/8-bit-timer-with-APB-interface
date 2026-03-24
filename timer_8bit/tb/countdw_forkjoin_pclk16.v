`timescale 1ps/1ps
// ===============================================================
// countdw_forkjoin_pclk16.v  
// ===============================================================
module countdw_forkjoin_pclk16;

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
  localparam [7:0] ADDR_TDR      = 8'h00;
  localparam [7:0] ADDR_TCR      = 8'h01;
  localparam [7:0] ADDR_TSR      = 8'h02;
  localparam       TSR_UDF_BIT   = 1;   

  integer start_int, n_underflow, N1, N2;
  reg [7:0] start_val;
  reg [7:0] tsr1, tsr2;
  integer pass_cnt, fail_cnt;

  initial begin
    // Waveform
    $dumpfile("countdw_forkjoin_pclk16.vcd");
    $dumpvars(0, countdw_forkjoin_pclk16);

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
    apb_write(ADDR_TSR, 8'h00); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm xuống  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, DOWN=0, EN=1, CLK_SEL=3  -> 0b0001_0000 = 0x13
    apb_write(ADDR_TCR, 8'h13);          // chạy đếm xuống theo clk_in[0]=pclk×8

    // --------- Tính số xung cần để tràn ------------------------
    n_underflow = start_val;   // số bước từ start tới 0x00 
    N1 = n_underflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_underflow=%0d  N1=%0d  N2=%0d", $time, n_underflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
 // Thread 1: chạy dài (kỳ vọng OVF=1)
      begin : TH1
        integer k;
        reg [7:0] tsr_read;
        reg saw_udf; saw_udf = 1'b0;

 // quét N1 xung clk_ena, mỗi xung đọc TSR một lần để bắt thời điểm set
        for (k = 0; k < N1; k = k + 1) begin
          wait_clk_ena_pulses(1);

 // đọc TSR để kiểm liên tục
          apb_read(ADDR_TSR, tsr_read);

  // Nếu bit UDF không phải 0:
          if (tsr_read[1] === 1'b1) begin
            saw_udf = 1'b1;
            $display("[%0t] [TH1] UDF observed at pulse %0d, TSR=0x%02h", $time, k+1, tsr_read);
          end
        end

  if (saw_udf) begin
    $display("[%0t] [TH1] PASS: UDF was set during the run (final TSR=0x%02h)", $time, tsr1);
    pass_cnt = pass_cnt + 1;
  end else begin
    $display("[%0t] [TH1] FAIL: UDF never set within N1=%0d pulses (final TSR=0x%02h)", $time, N1, tsr1);
    fail_cnt = fail_cnt + 1;
  end
end

      // Thread 2: chạy ngắn (kỳ vọng OVF=0)
      begin : TH2
        wait_clk_ena_pulses(N2);
        apb_read(ADDR_TSR, tsr2);
        apb_read(ADDR_TSR, tsr2);
        if (tsr2[TSR_UDF_BIT] === 1'b0) begin
          $display("[%0t] [TH2] PASS: UDF=0 after N2=%0d pulses", $time, N2);
          pass_cnt = pass_cnt + 1;
        end else begin
          $display("[%0t] [TH2] FAIL: UDF=1 (unexpected), TSR=0x%02h", $time, tsr2);
          fail_cnt = fail_cnt + 1;
        end
      end
    join

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
    $finish;
  end

endmodule