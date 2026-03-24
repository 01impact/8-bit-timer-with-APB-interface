`timescale 1ps/1ps
// ===============================================================
// tdr_test.v - TDR default-read (=8'h00) 
// ===============================================================
module tdr_test;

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

task random_value_test;
  input  [7:0]   addr;           // địa chỉ cần test
  input  integer n_attempts;     // số vòng lặp (vd 20)
  input          use_random;     // 0: ghi i; 1: ghi random
  integer i;
  integer ran_value;
  integer err_cnt;
  reg [7:0] read_data, read_delay, write_data;
begin
  err_cnt = 0;
  $display("\n[random_value_test] Addr = 8'h%02h | Attempts = %0d | Mode = %s",
           addr, n_attempts, use_random ? "RANDOM" : "SEQUENTIAL");

  // Check default value (in ra để quan sát)
  $display("[%0t ns] >> Check default value at 8'h%0h", $time, addr);
  apb_read(addr, read_data);
  $display("[%0t ns]     Default value = 0x%02h\n", $time, read_data);

  //  Write/Read n lần
  for (i = 0; i < n_attempts; i = i + 1) begin
    $display("[Attempt %0d] Write/Read at 8'h%0h", i, addr);

    if (use_random) begin
      ran_value  = $random(ran_value);
      write_data = ran_value[7:0];           // lấy random 8 bit từ thấp đến cao
    end else begin
      write_data = i[7:0];                   // tuần tự 0..255
    end

    // WRITE
    apb_write(addr, write_data);

    // READ lần 1: bắt giá trị trễ
    apb_read (addr, read_delay);

    // READ lần 2: giá trị ổn định → so sánh
    apb_read (addr, read_data);

    if (read_data === write_data) begin
      $display("[%0t ns]   [PASS] wr=0x%02h  rd=0x%02h", $time, write_data, read_data);
    end else begin
      $display("[%0t ns]   [FAIL] wr=0x%02h  rd=0x%02h", $time, write_data, read_data);
      err_cnt = err_cnt + 1;
    end

    $display("");
    @(posedge pclk);
  end

  if (err_cnt == 0)
    $display("[random_value_test] DONE: PASS (%0d attempts)\n", n_attempts);
  else
    $display("[random_value_test] DONE: FAIL %0d error(s) / %0d attempts\n", err_cnt, n_attempts);
end
endtask

task random_data_addr_test;
  input  [7:0] start_addr;   
  input  [7:0] end_addr;     
  integer i;
  reg [7:0] addr;
  integer ran_value;
  reg [7:0] rd_delay, rd, wr;
begin
  $display("\n###### Random write/read  ######");
  $display("Range: 8'h%02h .. 8'h%02h", start_addr, end_addr);

  addr = start_addr;
  for (i = 0; addr <= end_addr; i = i + 1) begin
    $display("[Attempt %0d] Random test on register 8'h%02h.", i, addr);

    // 1) Ghi random
    ran_value = $random(ran_value); 
    wr        = ran_value[7:0]; 
    apb_write(addr, wr);

    // 2) Đọc giá trị trễ: hứng giá trị trễ 1 chu kỳ → skip
    apb_read(addr, rd_delay);

    // Nếu ghi bị báo lỗi  ->  skip compare
    if (pslverr === 1'b1) begin
      $display("[%0t ns]   [INFO] PSLVERR=1 at addr 8'h%02h → skip compare",
               $time, addr);
    end else begin
      // 3) Đọc LẦN 2: giá trị đã được cập nhật → so sánh
      apb_read(addr, rd);
      if (rd === wr)
        $display("[%0t ns]   [PASS] addr=0x%02h  wr=0x%02h  rd=0x%02h", $time, addr, wr, rd);
      else
        $display("[%0t ns]   [FAIL] addr=0x%02h  wr=0x%02h  rd=0x%02h", $time, addr, wr, rd);
    end

    $display("");
    addr = addr + 8'h01;
    @(posedge pclk);
  end
end
endtask


  // ---------- Test sequence ----------
  localparam [7:0] TDR_ADDR = 8'h00;
  integer i;

  initial begin

    $dumpfile("tdr_apb.vcd");
    $dumpvars(0, tdr_test);

    // Reset
    preset_n = 1;
    #10 preset_n = 0;
    #8  @(posedge pclk); preset_n = 1;

    // Ghi và đọc giá trị random trên TDR (đ/c 0x00) và lặp lại 20 lần
    random_value_test (TDR_ADDR, 20, 1); 	

    #200 $finish;
  end

endmodule