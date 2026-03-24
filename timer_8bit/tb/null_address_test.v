  `timescale 1ps/1ps
// ===============================================================
// null_address_test.v - Write a random value to a random address.
// APB protocol-B tasks: apb_read / apb_write
// ===============================================================
module null_address_test;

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

  initial pclk = 1'b0;
  always #5 pclk = ~pclk;

  wire [3:0] clk_in = 4'b0000;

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

  // ---------- APB official tasks (protocol) ----------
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
      if(pslverr)
      $display("[%0t] READ read value at address 0x%02h is 0x%02h (PSLVERR=1)", $time, addr[7:0], data_out[7:0]);
	else
      $display("[%0t] READ read value at address 0x%02h is 0x%02h ",        $time, addr[7:0], data_out[7:0]);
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

task random_value_test;
  input  [7:0]   addr;           // địa chỉ cần test
  input  integer n_attempts;   // số vòng lặp (vd 256)
  input          use_random;   // 0: ghi i; 1: ghi random
  integer i;
  integer ran_value;
  reg [7:0] read_data, write_data;
begin
  $display("\n[REG_random_value_test] Addr = 8'h%02h | Attempts = %0d | Mode = %s",
           addr, n_attempts, use_random ? "RANDOM" : "SEQUENTIAL");

  //  Check default value
  $display("[%0t ns] >> Check default value at 8'h%0h", $time, addr);
  apb_read(addr, read_data);
  $display("[%0t ns]     Default value = 0x%02h\n", $time, read_data);

  //  Write/Read n lần
  for (i = 0; i < n_attempts; i = i + 1) begin
    $display("[Attempt %0d] Write/Read at 8'h%0h", i, addr);

    if (use_random) begin
      ran_value  = $random(ran_value);
      write_data = ran_value[7:0];           // lấy 8 bit thấp
    end else begin
      write_data = i[7:0];                   // tuần tự 0..255
    end

    apb_write(addr, write_data);
    apb_read (addr, read_data);

    $display("[%0t ns] - Attempt ended.\n", $time);
  end

  $display("[random_value_test] Done.\n");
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

    // Nếu ghi bị báo lỗi  →  skip compare
    if (pslverr === 1'b1) begin
      $display("[%0t ns]   [INFO] PSLVERR=-> NULL ADDRESS", $time);

    end else begin
      // 3) Đọc LẦN 2: giá trị đã được cập nhật -> so sánh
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
localparam [7:0] NULL_START = 8'h00;
localparam [7:0] NULL_END   = 8'h14;  

initial begin

  $dumpfile("null_addr.vcd");
  $dumpvars(0, null_address_test);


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

  $display("---- TEST DONE ----");
  #200 $finish;
end
endmodule