`timescale 1ps/1ps
module top_module_test;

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

  // ---------------- Define test ----------------------------
`define tdr_test
`define tcr_test
`define tsr_test
`define null_address
`define read_null_address

`define countup_forkjoin_clk2
`define countup_forkjoin_clk4
`define countup_forkjoin_clk8
`define countup_forkjoin_clk16

`define countdw_forkjoin_clk2
`define countdw_forkjoin_clk4
`define countdw_forkjoin_clk8
`define countdw_forkjoin_clk16

`define countup_pause_countup_clk2
`define countdw_pause_countup_clk2
`define countup_reset_countdw_clk2    
`define countdw_reset_countup_clk2

`define countup_reset_load_countdw_clk2
`define countdw_reset_load_countdw_clk2
`define fake_underflow
`define fake_overflow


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

    // 2) Đọc giá trị trễ: hứng giá trị trễ 1 chu kỳ 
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

  // ---------------- Test sequence -----------------

 // tdr_test
 `ifdef tdr_test
  localparam [7:0] TDR_ADDR = 8'h00;
  integer i;

  initial begin

    // Reset
    preset_n = 1;
    #10 preset_n = 0;
    #8  @(posedge pclk); preset_n = 1;

    $display("===== RANDOM WRITE/READ TCR for 20 attempts =====");
    // Ghi và đọc giá trị random trên TDR (đ/c 0x00) và lặp lại 20 lần
    random_value_test (TDR_ADDR, 20, 1); 	

    #200;
  end
  `endif
 
  //tcr_test
  `ifdef tcr_test
  localparam [7:0]  TCR_ADDR   = 8'h01;
  localparam [7:0]  MASK       = 8'b1011_0011;  // mặc định theo yêu cầu
  integer  pass_cnt, fail_cnt;
  reg [7:0] rd_delay, rd;

  initial begin

    preset_n = 1;
    #10 preset_n = 0;
    #8  @(posedge pclk); 
    preset_n = 1;

    pass_cnt = 0;
    fail_cnt = 0;

    $display("===== RANDOM WRITE/READ TCR for 20 attempts =====");
    // Lặp 20 lần:
    // Gọi random_value_test(TCR_ADDR, 1, 1) để ghi/đọc ngẫu nhiên qua task sẵn có
    // Sau đó tự đọc lại TCR 2 lần (bắt trễ & ổn định) và so sánh (RD & MASK) với MASK
    for (i = 0; i < 20; i = i + 1) begin
      $display("[Attempt %0d] Write/Read on TCR @ 0x%02h", i, TCR_ADDR);

      random_value_test(TCR_ADDR, 1, 1'b1); 

      apb_read(TCR_ADDR, rd_delay);  // lần 1: giá trị có thể còn trễ
      apb_read(TCR_ADDR, rd);        // lần 2: giá trị ổn định

      // So sánh với MASK 
      if (rd === MASK) begin
        pass_cnt = pass_cnt + 1;
        $display("[%0t ns]   [PASS] Read value=0x%02h  == MASK=0x%02h", 
                 $time, rd, MASK);
      end else begin
        fail_cnt = fail_cnt + 1;
        $display("[%0t ns]   [FAIL] Read value=0x%02h  != MASK=0x%02h  | RD=0x%02h", 
                 $time, rd, MASK, rd);
      end

      @(posedge pclk);
      $display("");
    end

    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #100;
  end
  `endif

  //tsr_test
  `ifdef tsr_test
  localparam [7:0]  TSR_ADDR     = 8'h02;   
  localparam [7:0]  TSR_DEFAULT  = 8'h02;   
  localparam integer N_ATTEMPTS  = 20;

  integer    ran_value;

  initial begin

    psel = 0; penable = 0; pwrite = 0;
    paddr = {ADDR_WIDTH{1'b0}};
    pwdata = {DATA_WIDTH{1'b0}};

    pass_cnt = 0; fail_cnt = 0;

    // Reset
    preset_n = 1;
    #10 preset_n = 0;
    #8  @(posedge pclk);
    preset_n = 1;

    $display("===== RANDOM WRITE/READ TSR for %0d attempts =====", N_ATTEMPTS);
    for (i = 0; i < N_ATTEMPTS; i = i + 1) begin
      $display("[Attempt %0d] Using random_value_test on TSR @ 0x%02h", i, TSR_ADDR);
      random_value_test(TSR_ADDR, 1, 1'b1); // 1 lần ghi/đọc random (log)

      // Double-read để chắc ổn định
      apb_read(TSR_ADDR, rd_delay);
      apb_read(TSR_ADDR, rd);

      // So sánh với 0
      if (rd === 8'h00) begin
        pass_cnt = pass_cnt + 1;
        $display("[%0t ns]   [PASS] Read value == 0x00", $time);
      end else begin
        fail_cnt = fail_cnt + 1;
        $display("[%0t ns]   [FAIL] Read value = 0x%02h (expected 0x00)", $time, rd);
      end

      @(posedge pclk);
      $display("");
    end

    // Summary
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #100;
  end
  `endif

  //null_address
  `ifdef null_address
  localparam [7:0] NULL_START = 8'h00;
  localparam [7:0] NULL_END   = 8'h14;  

  initial begin


  psel    = 1'b0; 
  penable = 1'b0; 
  pwrite  = 1'b0;
  paddr   = {ADDR_WIDTH{1'bx}}; 
  pwdata  = {DATA_WIDTH{1'bx}};

  preset_n = 1'b0;
  repeat (4) @(posedge pclk);
  preset_n = 1'b1;
  @(posedge pclk);

   $display("---- NULL ADDRESS TEST: write/read random @ 0x%02h..0x%02h ----", NULL_START, NULL_END);

  // Dải địa chỉ từ 00 đến 20 
  random_data_addr_test(NULL_START, NULL_END);  

  #200;
  end

  `endif
  
  //mixed_address_test
  `ifdef mixed_address_test  
  initial begin

    psel    = 1'b0;
    penable = 1'b0;
    pwrite  = 1'b0;
    paddr   = {ADDR_WIDTH{1'bx}};
    pwdata  = {DATA_WIDTH{1'bx}};
    // Reset
    preset_n = 1;
    #10 preset_n = 0;
    #8  @(posedge pclk); preset_n = 1;


    // GỌI BÀI TEST: dải 0x00 -> 0x07
    random_data_addr_test(8'h00, 8'h07);

  #200;
  end
  `endif
    
  //countup_forkjoin_clk2
  `ifdef countup_forkjoin_clk2
  localparam [7:0] ADDR_TDR      = 8'h00;
  localparam [7:0] ADDR_TCR      = 8'h01;
  localparam [7:0] ADDR_TSR      = 8'h02;
  localparam       TSR_OVF_BIT   = 0;   

  integer start_int, n_overflow, N1, N2;
  reg [7:0] start_val;
  reg [7:0] tsr1, tsr2;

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm lên  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30
    apb_write(ADDR_TCR, 8'h30);          // chạy đếm lên theo clk_in[0]=pclk×2

    // --------- Tính số xung cần để tràn ------------------------
    n_overflow = 256 - start_val;   // số bước từ start tới 0x255 
    N1 = n_overflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_overflow=%0d  N1=%0d  N2=%0d", $time, n_overflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
// Thread 1: chạy dài (kỳ vọng OVF=1)
begin : TH1
  integer k;
  reg [7:0] tsr_read;
  reg saw_ovf;
  saw_ovf = 1'b0;

  // quét N1 xung clk_ena, mỗi xung đọc TSR một lần để bắt thời điểm set
  for (k = 0; k < N1; k = k + 1) begin
    wait_clk_ena_pulses(1);

    // đọc TSR để kiểm liên tục
    apb_read(8'h02, tsr_read);

    // Nếu bit OVF không phải 0:
    if (tsr_read[0] === 1'b1) begin
      saw_ovf = 1'b1;
      $display("[%0t] [TH1] OVF observed at pulse %0d, TSR=0x%02h", $time, k+1, tsr_read);
    end
  end

  if (saw_ovf) begin
    $display("[%0t] [TH1] PASS: OVF was set during the run (final TSR=0x%02h)", $time, tsr_read);
    pass_cnt = pass_cnt + 1;
  end else begin
    $display("[%0t] [TH1] FAIL: OVF never set within N1=%0d pulses (final TSR=0x%02h)", $time, N1, tsr_read);
    fail_cnt = fail_cnt + 1;
  end
  end

      // Thread 2: chạy ngắn (kỳ vọng OVF=0)
      begin : TH2
        wait_clk_ena_pulses(N2);
        apb_read(ADDR_TSR, tsr2);
        apb_read(ADDR_TSR, tsr2);
        if (tsr2[TSR_OVF_BIT] === 1'b0) begin
          $display("[%0t] [TH2] PASS: OVF=0 after loading N2=%0d pulses", $time, N2);
          pass_cnt = pass_cnt + 1;
        end else begin
          $display("[%0t] [TH2] FAIL: OVF=1 (not expected)  TSR=0x%02h", $time, tsr2);
          fail_cnt = fail_cnt + 1;
        end
      end
    join

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
   end
  `endif
      
  // countup_forkjoin_clk4
  `ifdef countup_forkjoin_clk4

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm lên  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30
    apb_write(ADDR_TCR, 8'h31);          // chạy đếm lên theo clk_in[1]=pclk×4

    // --------- Tính số xung cần để tràn ------------------------
    n_overflow = 256 - start_val;   // số bước từ start tới 0x255 
    N1 = n_overflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_overflow=%0d  N1=%0d  N2=%0d", $time, n_overflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
// Thread 1: chạy dài (kỳ vọng OVF=1)
begin : TH1_1
  integer k;
  reg [7:0] tsr_read;
  reg saw_ovf;
  saw_ovf = 1'b0;

  // quét N1 xung clk_ena, mỗi xung đọc TSR một lần để bắt thời điểm set
  for (k = 0; k < N1; k = k + 1) begin
    wait_clk_ena_pulses(1);

    // đọc TSR để kiểm liên tục
    apb_read(8'h02, tsr_read);

    // Nếu bit OVF không phải 0:
    if (tsr_read[0] === 1'b1) begin
      saw_ovf = 1'b1;
      $display("[%0t] [TH1] OVF observed at pulse %0d, TSR=0x%02h", $time, k+1, tsr_read);
    end
  end

  if (saw_ovf) begin
    $display("[%0t] [TH1] PASS: OVF was set during the run (final TSR=0x%02h)", $time, tsr_read);
    pass_cnt = pass_cnt + 1;
  end else begin
    $display("[%0t] [TH1] FAIL: OVF never set within N1=%0d pulses (final TSR=0x%02h)", $time, N1, tsr_read);
    fail_cnt = fail_cnt + 1;
  end
end

      // Thread 2: chạy ngắn (kỳ vọng OVF=0)
      begin : TH2_1
        wait_clk_ena_pulses(N2);
        apb_read(ADDR_TSR, tsr2);
        apb_read(ADDR_TSR, tsr2);
        if (tsr2[TSR_OVF_BIT] === 1'b0) begin
          $display("[%0t] [TH2] PASS: OVF=0 after loading N2=%0d pulses", $time, N2);
          pass_cnt = pass_cnt + 1;
        end else begin
          $display("[%0t] [TH2] FAIL: OVF=1 (not expected)  TSR=0x%02h", $time, tsr2);
          fail_cnt = fail_cnt + 1;
        end
      end
    join

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end    
  `endif

  // countup_forkjoin_clk8
  `ifdef countup_forkjoin_clk8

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm lên  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30
    apb_write(ADDR_TCR, 8'h32);          // chạy đếm lên theo clk_in[2]=pclk×8

    // --------- Tính số xung cần để tràn ------------------------
    n_overflow = 256 - start_val;   // số bước từ start tới 0x255 
    N1 = n_overflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_overflow=%0d  N1=%0d  N2=%0d", $time, n_overflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
// Thread 1: chạy dài (kỳ vọng OVF=1)
begin : TH1_2
  integer k;
  reg [7:0] tsr_read;
  reg saw_ovf;
  saw_ovf = 1'b0;

  // quét N1 xung clk_ena, mỗi xung đọc TSR một lần để bắt thời điểm set
  for (k = 0; k < N1; k = k + 1) begin
    wait_clk_ena_pulses(1);

    // đọc TSR để kiểm liên tục
    apb_read(8'h02, tsr_read);

    // Nếu bit OVF không phải 0:
    if (tsr_read[0] === 1'b1) begin
      saw_ovf = 1'b1;
      $display("[%0t] [TH1] OVF observed at pulse %0d, TSR=0x%02h", $time, k+1, tsr_read);
    end
  end

  if (saw_ovf) begin
    $display("[%0t] [TH1] PASS: OVF was set during the run (final TSR=0x%02h)", $time, tsr_read);
    pass_cnt = pass_cnt + 1;
  end else begin
    $display("[%0t] [TH1] FAIL: OVF never set within N1=%0d pulses (final TSR=0x%02h)", $time, N1, tsr_read);
    fail_cnt = fail_cnt + 1;
  end
end

      // Thread 2: chạy ngắn (kỳ vọng OVF=0)
      begin : TH2_2
        wait_clk_ena_pulses(N2);
        apb_read(ADDR_TSR, tsr2);
        apb_read(ADDR_TSR, tsr2);
        if (tsr2[TSR_OVF_BIT] === 1'b0) begin
          $display("[%0t] [TH2] PASS: OVF=0 after loading N2=%0d pulses", $time, N2);
          pass_cnt = pass_cnt + 1;
        end else begin
          $display("[%0t] [TH2] FAIL: OVF=1 (not expected)  TSR=0x%02h", $time, tsr2);
          fail_cnt = fail_cnt + 1;
        end
      end
    join

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end
  `endif
      
  // countup_forkjoin_clk16
  `ifdef countup_forkjoin_clk16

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm lên  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30
    apb_write(ADDR_TCR, 8'h33);          // chạy đếm lên theo clk_in[2]=pclk×16

    // --------- Tính số xung cần để tràn ------------------------
    n_overflow = 256 - start_val;   // số bước từ start tới 0x255 
    N1 = n_overflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_overflow=%0d  N1=%0d  N2=%0d", $time, n_overflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
  // Thread 1: chạy dài (kỳ vọng OVF=1)
begin : TH1_3
  integer k;
  reg [7:0] tsr_read;
  reg saw_ovf;
  saw_ovf = 1'b0;

  // quét N1 xung clk_ena, mỗi xung đọc TSR một lần để bắt thời điểm set
  for (k = 0; k < N1; k = k + 1) begin
    wait_clk_ena_pulses(1);

    // đọc TSR để kiểm liên tục
    apb_read(8'h02, tsr_read);

    // Nếu bit OVF không phải 0:
    if (tsr_read[0] === 1'b1) begin
      saw_ovf = 1'b1;
      $display("[%0t] [TH1] OVF observed at pulse %0d, TSR=0x%02h", $time, k+1, tsr_read);
    end
  end

  if (saw_ovf) begin
    $display("[%0t] [TH1] PASS: OVF was set during the run (final TSR=0x%02h)", $time, tsr1);
    pass_cnt = pass_cnt + 1;
  end else begin
    $display("[%0t] [TH1] FAIL: OVF never set within N1=%0d pulses (final TSR=0x%02h)", $time, N1, tsr1);
    fail_cnt = fail_cnt + 1;
  end
end

      // Thread 2: chạy ngắn (kỳ vọng OVF=0)
      begin : TH2_3
        wait_clk_ena_pulses(N2);
        apb_read(ADDR_TSR, tsr2);
        apb_read(ADDR_TSR, tsr2);
        if (tsr2[TSR_OVF_BIT] === 1'b0) begin
          $display("[%0t] [TH2] PASS: OVF=0 after loading N2=%0d pulses", $time, N2);
          pass_cnt = pass_cnt + 1;
        end else begin
          $display("[%0t] [TH2] FAIL: OVF=1 (not expected)  TSR=0x%02h", $time, tsr2);
          fail_cnt = fail_cnt + 1;
        end
      end
    join

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end
  `endif
   
  
  // countdw_forkjoin_clk2
  `ifdef countdw_forkjoin_clk2
  localparam       TSR_UDF_BIT   = 1;   
  integer n_underflow;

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm xuống  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, DOWN=0, EN=1, CLK_SEL=0  -> 0b0001_0000 = 0x10
    apb_write(ADDR_TCR, 8'h10);          // chạy đếm xuống theo clk_in[0]=pclk×2

    // --------- Tính số xung cần để tràn ------------------------
    n_underflow = start_val;   // số bước từ start tới 0x00 
    N1 = n_underflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_underflow=%0d  N1=%0d  N2=%0d", $time, n_underflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
 // Thread 1: chạy dài (kỳ vọng OVF=1)
      begin : TH1_4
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
      begin : TH2_4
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
  end
  `endif
    
  // countdw_forkjoin_clk4
  `ifdef countdw_forkjoin_clk4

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm xuống  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, DOWN=0, EN=1, CLK_SEL=1  -> 0b0001_0000 = 0x10
    apb_write(ADDR_TCR, 8'h11);          // chạy đếm xuống theo clk_in[0]=pclk×4

    // --------- Tính số xung cần để tràn ------------------------
    n_underflow = start_val;   // số bước từ start tới 0x00 
    N1 = n_underflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_underflow=%0d  N1=%0d  N2=%0d", $time, n_underflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
 // Thread 1: chạy dài (kỳ vọng OVF=1)
      begin : TH1_5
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
      begin : TH2_5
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
  end
  `endif
      
  // countdw_forkjoin_clk8
  `ifdef countdw_forkjoin_clk8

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

    // --------- Ghi TDR và LOAD + cấu hình đếm xuống  ---
    apb_write(ADDR_TDR, start_val);      // TDR <= start

    // LOAD=1 (EN=0)
    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    // LOAD=0, DOWN=0, EN=1, CLK_SEL=2  -> 0b0001_0000 = 0x12
    apb_write(ADDR_TCR, 8'h12);          // chạy đếm xuống theo clk_in[0]=pclk×8

    // --------- Tính số xung cần để tràn ------------------------
    n_underflow = start_val;   // số bước từ start tới 0x00 
    N1 = n_underflow ;            // Thread 1: đảm bảo vượt ngưỡng
    N2 = (2 * N1) / 3;              // Thread 2: ngắn hơn ~2/3

    $display("[%0t] N_underflow=%0d  N1=%0d  N2=%0d", $time, n_underflow, N1, N2);
	

    // --------- Chạy song song 2 thread -------------------------
    fork
 // Thread 1: chạy dài (kỳ vọng OVF=1)
      begin : TH1_6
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
      begin : TH2_6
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
  end
  `endif
      
  // countdw_forkjoin_clk16
  `ifdef countdw_forkjoin_clk16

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
    apb_write(ADDR_TSR, 8'hFF); // clear OVF/UDF 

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
      begin : TH1_7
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
      begin : TH2_7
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
  end
  `endif

  //countup_pause_countup_clk2
  `ifdef countup_pause_countup_clk2

localparam integer COUNT_PAUSE = 16;
integer N_overflow, RUN1, RUN2;
reg [7:0] tsr_after_pause, tsr_final;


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

    // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30
    apb_write(ADDR_TCR, 8'h30);          // chạy đếm lên theo clk_in[0]=pclk×2


    // Số xung cần để tràn khi đếm lên
    N_overflow = 256 - start_val;
    RUN1 = N_overflow/2;             // chạy nửa chặng rồi pause
    if (RUN1 < 1) RUN1 = 1;
    RUN2 = (N_overflow - RUN1) + 2;  // phần còn lại 
    $display("[%0t] N_overflow=%0d  RUN1=%0d  PAUSE=%0d  RUN2~=%0d",
             $time, N_overflow, RUN1, COUNT_PAUSE, RUN2);

    // --------- RUN-1: chạy một đoạn rồi pause -------------------
    wait_clk_ena_pulses(RUN1);

    apb_write(ADDR_TCR, 8'h20);       // PAUSE (EN=0, UP=1, CLK_SEL=00)

    // Đợi qua thời gian pause (theo xung clk_ena để đồng nhất)
    wait_clk_ena_pulses(COUNT_PAUSE);

    // Kiểm tra sau pause: OVF phải = 0
    apb_read(ADDR_TSR, tsr_after_pause);
    if (tsr_after_pause[TSR_OVF_BIT] === 1'b0) begin
      $display("[%0t] [PAUSE] 1st RUN PASS: OVF=0 during pause (TSR=0x%02h)", $time, tsr_after_pause);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [PAUSE] 1st RUN FAIL: OVF=1 during pause (TSR=0x%02h)", $time, tsr_after_pause);
      fail_cnt = fail_cnt + 1;
    end

    // --------- RUN-2: resume & chờ overflow ---------------------
    apb_write(ADDR_TCR, 8'h30);     // [7]=0 LOAD, [5]=1 UP, [4]=1 EN, [1:0]=2'b00
    
    // Đồng bộ: chờ xung clk_ena đầu tiên sau resume
    wait_clk_ena_pulses(1);
 
    wait_clk_ena_pulses(RUN2 + 4);    
    apb_read(ADDR_TSR, tsr_final);
    apb_read(ADDR_TSR, tsr_final);
    if (tsr_final[TSR_OVF_BIT] === 1'b1) begin
      $display("[%0t] [RESUME] 2nd RUN PASS: OVF set after resume (TSR=0x%02h)", $time, tsr_final);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [RESUME] 2nd RUN FAIL: OVF not set after resume (TSR=0x%02h)", $time, tsr_final);
      fail_cnt = fail_cnt + 1;
    end

    // --------- Tổng kết ----------------------------------------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end
  `endif

  //countdw_pause_countdw_clk2
  `ifdef countdw_pause_countdw_clk2


localparam integer COUNT_PAUSE = 16;
integer  N_underflow;
reg [7:0] tsr_after_pause;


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
  end

  `endif

  //countup_reset_countdw_clk2
  `ifdef countup_reset_countdw_clk2

  integer  N_underflow, RUN_UP;
  reg [7:0] rd_tdr, rd_tcr, rd_tsr;

  initial begin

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

    // ---------- Phase 1: Count-UP đến khi reset  ----------
    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h30);          // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);

    // Chạy một đoạn ngắn (đảm bảo chưa overflow)
    N_overflow = 256 - start_val;
    RUN_UP     = (N_overflow > 12) ? (N_overflow/3) : 4;   // chọn ~1/3 quãng đường tới tràn (hoặc 4 xung khi gần sát tràn)
    $display("[%0t] N_overflow=%0d  RUN_UP=%0d ",
             $time, N_overflow, RUN_UP);
     
    wait_clk_ena_pulses(RUN_UP);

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

    // ---------- Phase 2: Count-DOWN đến khi UDF  ----------

    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h10);          // LOAD=0, DOWN=0, EN=1, CLK_SEL=0  -> 0b0001_0000 = 0x10

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);
    
    // Đếm xuống đến underflow (255 -> 0), rồi kiểm tra UDF
    N_underflow = start_val;
    $display("[%0t] N_underflow=%0d ",
             $time, N_underflow);

    wait_clk_ena_pulses(N_underflow);    
    apb_read(ADDR_TSR, tsr_final);
    apb_read(ADDR_TSR, tsr_final);

    if (tsr_final[TSR_UDF_BIT] === 1'b1) begin
      $display("[%0t] [COUNT DOWN] PASS: UDF is set after RESET (TSR=0x%02h)", $time, tsr_final);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [COUNT DOWN] FAIL: UDF is not set after RESET (TSR=0x%02h)", $time, tsr_final);
      fail_cnt = fail_cnt + 1;
    end

    // ---------- Summary ----------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end
  `endif

  //countdw_reset_countup_clk2
  `ifdef countdw_reset_countup_clk2

  integer  RUN_DOWN;

  initial begin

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

    // ---------- Phase 2: Count-UP đến khi OVF  ----------

    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h30);          // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);
    
    // Đếm lên đến overflow (0 -> 255), rồi kiểm tra OVF
    N_overflow = 256 - start_val;
    $display("[%0t] N_overflow=%0d ",
             $time, N_overflow);

    wait_clk_ena_pulses(N_overflow + 2);    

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
    #200;
  end         
  `endif

  //countup_reset_load_countdw_clk2
  `ifdef countup_reset_load_countdw_clk2

  integer  mid_int;
  reg [7:0]  mid_val;

  initial begin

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

    // ---------- Phase 1: Count-UP đến khi reset  ----------
    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h30);          // LOAD=0, UP=1, EN=1, CLK_SEL=0  -> 0b0011_0000 = 0x30

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);

    // Chạy một đoạn ngắn (đảm bảo chưa overflow)
    N_overflow = 256 - start_val;
    RUN_UP     = (N_overflow > 12) ? (N_overflow/3) : 4;   // chọn ~1/3 quãng đường tới tràn (hoặc 4 xung khi gần sát tràn)
    $display("[%0t] N_overflow=%0d  RUN_UP=%0d ",
             $time, N_overflow, RUN_UP);
     
    wait_clk_ena_pulses(RUN_UP);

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

    // ---------- Phase 2: Load giá trị mới và Count-DOWN đến khi UDF  ----------

    // ---------- Random middle start < 255 ----------
   
    mid_int = $urandom;
    mid_val = mid_int[7:0];
    if (mid_val == 8'hFF) mid_val = 8'hFE;
    $display("[%0t] Mid value (TDR) = 0x%0h (%0d)", $time, mid_val, mid_val);

    apb_write(ADDR_TSR, 8'hFF);  

    apb_write(ADDR_TDR, start_val);      // TDR <= start

    apb_write(ADDR_TCR, 8'h80);          // [7]=1 (LOAD bit)

    apb_write(ADDR_TCR, 8'h10);          // LOAD=0, DOWN=0, EN=1, CLK_SEL=0  -> 0b0001_0000 = 0x10

    // Đồng bộ mốc sau khi bật EN
    wait_clk_ena_pulses(1);
    
    // Đếm xuống đến underflow (0 -> 255), rồi kiểm tra UDF
    N_underflow = mid_val + 1;
    RUN_DOWN     = (N_underflow > 12) ? (N_underflow/3) : 4;   // chọn ~1/3 quãng đường tới tràn (hoặc 4 xung khi gần sát tràn)
    $display("[%0t] N_underflow=%0d  RUN_DOWN=%0d ",
             $time, N_underflow, RUN_DOWN);

    wait_clk_ena_pulses(N_underflow + 2);    
    apb_read(ADDR_TSR, tsr_final);
    apb_read(ADDR_TSR, tsr_final);

    if (tsr_final[TSR_UDF_BIT] === 1'b1) begin
      $display("[%0t] [COUNT DOWN] PASS: UDF is set after RESET (TSR=0x%02h)", $time, tsr_final);
      pass_cnt = pass_cnt + 1;
    end else begin
      $display("[%0t] [COUNT DOWN] FAIL: UDF is not set after RESET (TSR=0x%02h)", $time, tsr_final);
      fail_cnt = fail_cnt + 1;
    end

    // ---------- Summary ----------
    $display("SUMMARY: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
    #200;
  end
  `endif

  //countdw_reset_load_countdw_clk2
  `ifdef countdw_reset_load_countdw_clk2

  initial begin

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
    #200;
  end
  `endif

  //fake_underflow
  `ifdef fake_underflow

  initial begin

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

    #200;
  end         
  `endif 
          
  //fake_overflow
  `ifdef fake_overflow

  initial begin

    // Reset & init
    psel=0; penable=0; pwrite=0; paddr=0; pwdata=0;

    preset_n = 1'b0;
    repeat (8) @(posedge pclk);
    preset_n = 1'b1;

    // Timer disabled, chọn pclk×2
    apb_write(ADDR_TSR, 8'hFF);       // clear flags
    apb_write(ADDR_TCR, 8'h20);       // EN=0, UP=1, clk_sel=00

    // LOAD 255 vào TCNT
    apb_write(ADDR_TDR, 8'hFF);
    apb_write(ADDR_TCR, 8'h80);       // LOAD pulse
    apb_write(ADDR_TCR, 8'h20);       // LOAD off, EN=0, UP=1

    // LOAD 0 vào TCNT (vẫn EN=0)
    apb_write(ADDR_TDR, 8'h00);
    apb_write(ADDR_TCR, 8'h80);       // LOAD pulse
    apb_write(ADDR_TCR, 8'h20);       // LOAD off

    // Đọc TSR và kiểm UDF phải = 0 (không được “fake underflow”)
    apb_read(ADDR_TSR, rd_tsr);
    apb_read(ADDR_TSR, rd_tsr);
    if (rd_tsr[TSR_OVF_BIT] === 1'b0)
      $display("[%0t] FAKE_OVERFLOW PASS: OVF=0 (TSR=0x%02h)", $time, rd_tsr);
    else
      $display("[%0t] FAKE_OVERFLOW FAIL: OVF=1 (TSR=0x%02h)", $time, rd_tsr);
    #200;
  end
  `endif
  
endmodule


