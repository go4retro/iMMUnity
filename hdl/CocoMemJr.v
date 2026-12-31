`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    23:29:06 03/23/2018 
// Design Name: 
// Module Name:    CocoMemJr 
// Project Name: 
// Target Devices: 
// Tool versions: 
// Description: 
//
// Dependencies: 
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module CocoMemJr(
					  input _reset,
                 input e,
                 input q,
					  input ba,
                 input r_w_cpu,
                 input [15:0]address_cpu,
                 inout [7:0]data_cpu,
                 output r_w_brd,
                 output [15:13]address_brd,
                 inout [7:0]data_brd,
                 output _we_dat_l,
                 output _we_dat_h,
                 output [14:0]address_dat,
                 inout [15:0]data_dat,
					  output _we_mem,
					  output [20:0]address_mem,
					  inout [7:0]data_mem,
					  output [2:0]bank,
					  output _irq,
					  output _firq
					 );


//`define BANKER

wire ce_fxxx;
wire ce_ffxx;
wire ce_fexx;
wire ce_crm;
wire ce_mmu_regs;
wire ce_init0;
wire ce_init1;
wire ce_dat;
wire ce_mem;
wire we_dat_l;
wire we_dat_h;

wire flag_mmu_enabled;
wire flag_crm_enabled;
wire flag_coco;
wire dat_task_active; 						// 1 bit of task register for now.

reg [20:13]address_out;
reg [4:0]address_dat_out;
reg [7:0]data_out;

`ifdef TIMER
`else
assign _irq = 									1'bz;
assign _firq = 								1'bz;
`endif

// fexx or ffxx
assign ce_fxxx =                       (address_cpu[15:9] == 7'b1111111); 			
assign ce_fexx =                       ce_fxxx & (address_cpu[8] == 0);
assign ce_ffxx =                       ce_fxxx & (address_cpu[8] == 1);	
//ff9x
assign ce_mmu_regs =                   ce_ffxx & (address_cpu[7:4] == 4'h9);
//ff90
assign ce_init0 =                      ce_mmu_regs & (address_cpu[3:0] == 4'h0);
//ff91
assign ce_init1 =                      ce_mmu_regs & (address_cpu[3:0] == 4'h1);

//ffax
assign ce_dat =                        ce_ffxx & (address_cpu[7:4] == 4'ha);
//if CRM enabled, and ffex
assign ce_crm =                        flag_crm_enabled & ce_fexx;

/*
	There's a nuance here. If we're using internal memory, the simple approach
	is to open a hole in the memory map for the motherboard 64kB RAM (in this
	design, we've put this at the bottom of the physical address space), and 
	use internal memory when the virtual address is not ffxx and the address is
	not in the lowest 64kB. 
	
	However, that introduces a bug if the programmer maps the $3f bank (top
	8kB of motherboard RAM space) into a bank where the top 256 bytes can be
	written (any bank except the top one, in effect). For example, let's say
	bank $3f is mapped into $ffa0. The code then accesses the top 8kB of
	motherboard RAM (or ROM) via an access to $0000-$1fff. All is well until
	we get to $1f00. The code reads from $1f00, the DAT converts that to $ff00,
   and tries to read from $fff0 on the motherboard, expecting a RAM read. But,
	$ffxx is IO and vectors, so the SAM reads from IO. 

	To counteract that, this design creates a 256 byte RAM mirror in internal
	RAM for that space.  So, if code is not explicitly accessing ffxx, but the
	translated address is ffxx, read/write from internal memory.
 */

/* If we're in the lowest 64kB, it's CoCo RAM */
assign flag_cocoram =						(address_out[20:16] == 5'b0);

assign flag_alt_vectors =              (address_cpu[7:5] == 3'b111 
													 & !flag_coco
													);
													
assign bank[0] = flag_coco;
assign bank[1] = flag_coco;
assign bank[2] = flag_coco;
/*
	We could qualify this  with flag_cocoram and then you could have
	internal memory mapped at $e000-$ffff everywhere except the lowest
	64kB, but then IO would be gone and vectors need to be pinned or else
	every different mapping into bank 7 would need separate vectors.  It's
	something to consider, but not yet.
*/
assign ce_io = 								(ce_ffxx & !flag_alt_vectors);

// The first one below does not work, and the second seems too complex, but works.
//assign ce_mem =               			!(ce_io | (flag_cocoram & !ce_ffxx));
/*
	if the memory address is either
		not in the bottom 64kB
		or
		it is, and we're in bank 07 (cocoram & 15:13 = 111)
		and we're in the top 256 bytes (12:8 = 11111)
		and the CPU did not actually ask for IO (io)
		(which is the case where top of memory is mapped somewhere else
		 so we need to use some internal RAM for it)
 */
assign ce_mem =               			(!flag_cocoram
													 | (flag_cocoram
   													 && (address_out[15:13] == 3'b111)
														 && (address_cpu[12:8] == 5'b11111)
														 && !ce_io
														)
													);   // hole at bank 00-07 for main memory

assign we_mem =                        e                    // top half of E
													& !ba
                                       & !r_w_cpu           // write cycle
                                       & ce_mem;    			// anything but pages 0-7
													

assign we_dat_l =                      e                    // top half of E
													& !ba
                                       & !r_w_cpu           // write cycle
                                       & ce_dat;  
													
assign we_dat_h = 							0;

assign _we_dat_l =                     !we_dat_l;
assign _we_dat_h =                     !we_dat_h;
assign _we_mem = 								!we_mem;

assign data_brd =                      (!ce_mem & !ba & !r_w_cpu & (e | q) ? data_cpu : 8'bz);
assign data_mem =                      (ce_mem & !ba & !r_w_cpu & (e | q) ? data_cpu : 8'bz);
assign data_cpu =                      (r_w_cpu ? data_out : 8'bz);
// might need !ba on these, not sure
assign data_dat[7:0] =                 (we_dat_l ? data_cpu : 8'bz);
assign data_dat[15:8] =                (we_dat_h ? data_cpu : 8'bz);

// we need write to only happen with ce_mem is inactive
assign r_w_brd =                       !(!ba & !r_w_cpu & !ce_mem) ;

assign address_dat[14:0] =             address_dat_out;
// we may need to set address_brd to ffff or something when mem is being read.
assign address_brd[15:13] =            (!ba & (e | q) ? address_out[15:13] : 3'bz);

assign address_mem = 						{address_out, address_cpu[12:0]};

register #(.WIDTH(1))                  reg_mmu(e, !_reset, !r_w_cpu & ce_init0, data_cpu[6], flag_mmu_enabled);
register #(.WIDTH(1))       				reg_crm(e, !_reset, !r_w_cpu & ce_init0, data_cpu[3], flag_crm_enabled);
register #(.WIDTH(1), .RESET(1))       reg_mode(e, !_reset, !r_w_cpu & ce_init0, data_cpu[7], flag_coco);
register #(.WIDTH(1))                  reg_dat_task_lo(e, !_reset, !r_w_cpu & ce_init1, data_cpu[0], dat_task_active);

// data for CPU
always @(*)
begin
   if(ce_init0)                                 // if accessing mmu register init0
      data_out = {flag_coco,flag_mmu_enabled,2'b0,flag_crm_enabled,3'b0};
   else if(ce_init1)           						// read active task low bits
      data_out = {7'b0, dat_task_active}; 
   //else if(ce_task_hi)         						// read active task high bits
   //   data_out = {'b0, dat_task_active[11:5]}; 
   else if(ce_dat)              // read MMU task regs low bytes
      data_out = data_dat[7:0];
	else if(ce_mem)
	   data_out = data_mem;
	else	
		data_out = data_brd;
end

// address for DAT
always @(*)
begin
   if(ce_dat)                   						// DAT register access
      address_dat_out = address_cpu[3:0];
   else                                         // DAT MMU usage
      address_dat_out = {dat_task_active, address_cpu[15:13]};
end

// Address for MEM (internal or otherwise)

/*
	If the MMU is off, force upper address bits to 0
	If the MMU is on, use the task register to select a page of bank
	settings and then use the upper 3 bits of the address to select the bank
	of RAM for access.
	
	The CC3 interestingly maps the ROMs into banks 3c-3f, whereas in the 
	CC3, they are in the upper 32kB of the 64kB address range. This suggests
	that 38-3f in the CC3 represent the original 64kB of memory. Thus, this
	design also maps bank 38-3f to the original CC2 memory space, RAM and ROM.
	To make it a bit easier to perform calculations, we invert address lines
	16,17,18, which translates 38-3f into 00-07. Then, we can simply check for
	bank = 0 to denote motherboard memory. 
		
	If the CRM bit is on and ce_fexx, pin the bank to 3f (translated to 07).
	
	If the virtual address lies in ffxx, do the same.
 */

always @(*)
begin
	if(!flag_mmu_enabled)
	begin
		address_out[20:13] = {5'b0, address_cpu[15:13]};
	end
	else // MMU enabled
	begin
		if (ce_crm | ce_ffxx)
			address_out[20:13] = 8'h07;  	// inversion of 3f
		else                             // otherwise, pass through upper 3 bits.
			address_out[20:13] = {data_dat[7:6], !data_dat[5], !data_dat[4], !data_dat[3], data_dat[2:0]};  // invert bits 3,4,5
	end
end

`define TIMER
`ifdef TIMER
wire irq_enabled;
wire firq_enabled;
wire flag_fast;
wire flag_src_fast;
wire [11:0]timer_val;

reg [8:0]scaler;
reg [7:0]scaler2;
reg [11:0]timer;

assign ce_timer_irq =						ce_mmu_regs & (address_cpu[3:0] == 4'h2);
assign ce_timer_firq =						ce_mmu_regs & (address_cpu[3:0] == 4'h3);
assign ce_timer_hi =							ce_mmu_regs & (address_cpu[3:0] == 4'h4);
assign ce_timer_lo =							ce_mmu_regs & (address_cpu[3:0] == 4'h5);
assign ce_flag =								ce_ffxx & (address_cpu[7:1] == 7'b1101011);  // $ffd6/7
assign ce_flag_slow =						ce_flag & !address_cpu[0];
assign ce_flag_fast =						ce_flag & address_cpu[0];

assign clk_src = 								(flag_src_fast ? (scaler == 0) : (scaler2 == 0));
assign timer_zero = 							(timer == 0);

always @(posedge clk_src)
begin
	if(!_reset)
		timer <= 0;
	else if((!r_w_cpu & ce_timer_hi) | timer_zero)
	begin
		timer <= timer_val;
	end
end

assign _irq = 									(timer_zero & irq_enabled ? 0 : 1'bz);
assign _firq = 								(timer_zero & firq_enabled ? 0 : 1'bz);

register #(.WIDTH(1))                  reg_timer_sel(e, !_reset, !r_w_cpu & ce_init0, data_cpu[5], flag_src_fast);
register #(.WIDTH(1))                  reg_timer_irq(e, !_reset, !r_w_cpu & ce_timer_irq, data_cpu[5], irq_enabled);
register #(.WIDTH(1))                  reg_timer_firq(e, !_reset, !r_w_cpu & ce_timer_firq, data_cpu[5], firq_enabled);
register #(.WIDTH(4))                  reg_timer_hi(e, !_reset, !r_w_cpu & ce_timer_hi, data_cpu[3:0], timer_val[11:8]);
register #(.WIDTH(8))                  reg_timer_lo(e, !_reset, !r_w_cpu & ce_timer_lo, data_cpu, timer_val[7:0]);
register #(.WIDTH(1))                  reg_cpu_speed(e, !_reset | (!r_w_cpu & ce_flag_slow), !r_w_cpu & ce_flag_fast, data_cpu[5], flag_fast);


always @(posedge e)
begin
	scaler <= scaler + 1;
	if((flag_fast & (scaler == 500)) | !flag_fast & (scaler == 250))
	begin
		scaler <= 0;
	end
end

assign clk2 = (scaler == 0);

always @(posedge clk2)
begin
	scaler2 <= scaler2 + 1;
	if(scaler == 228)
	begin
		scaler2 <= 0;
	end
end
`endif

endmodule
