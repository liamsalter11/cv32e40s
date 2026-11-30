// Copyright 2022 Silicon Labs, Inc.
//
// This file, and derivatives thereof are licensed under the
// Solderpad License, Version 2.0 (the "License").
//
// Use of this file means you agree to the terms and conditions
// of the license and are in full compliance with the License.
//
// You may obtain a copy of the License at:
//
//     https://solderpad.org/licenses/SHL-2.0/
//
// Unless required by applicable law or agreed to in writing, software
// and hardware implementations thereof distributed under the License
// is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS
// OF ANY KIND, EITHER EXPRESSED OR IMPLIED.
//
// See the License for the specific language governing permissions and
// limitations under the License.

////////////////////////////////////////////////////////////////////////////////
// Design Name:    cv32e40s_obi_watchdog                                      //
// Project Name:   CV32E40S                                                   //
// Language:       SystemVerilog                                              //
//                                                                            //
// Description:    Detects a stalled OBI bus                                  //
////////////////////////////////////////////////////////////////////////////////

module cv32e40s_obi_watchdog
#(
  parameter int unsigned MAX_OUTSTANDING = 2,
  parameter int unsigned TIMEOUT         = 256
)
(
  input logic clk,
  input logic rst_n,

  // OBI handshake signals
  input logic obi_req_i,
  input logic obi_gnt_i,
  input logic obi_rvalid_i,

  output logic timeout_o
);

  if (TIMEOUT == 0) begin : g_disabled

    assign timeout_o = 1'b0;

  end else begin : g_enabled

    if (TIMEOUT == 1) begin : g_bad_timeout
      $error("cv32e40s_obi_watchdog: TIMEOUT must be 0 or >=2");
    end

    typedef logic [$clog2(TIMEOUT)-1:0] wdog_t;

    wdog_t wdog_q;
    logic  count_up, count_down;

    // Outstanding transaction counter
    logic [$clog2(MAX_OUTSTANDING+1)-1:0] outstanding_q, outstanding_d;

    assign timeout_o = (wdog_q == wdog_t'(TIMEOUT-1));

    // Match the integrity FIFO counting
    assign count_up   = obi_req_i & obi_gnt_i;
    assign count_down = obi_rvalid_i & (outstanding_q != '0);

    always_comb begin
      unique case ({count_up, count_down})
        2'b01 : begin
          outstanding_d = outstanding_q - 1'b1;
        end
        2'b10 : begin
          outstanding_d = outstanding_q + 1'b1;
        end
        default : begin
          outstanding_d = outstanding_q;
        end
      endcase
    end

    always_ff @(posedge clk, negedge rst_n) begin
      if (~rst_n) begin
        outstanding_q <= '0;
        wdog_q <= '0;
      end else begin
        outstanding_q <= outstanding_d;

        if ((outstanding_q == '0) | obi_rvalid_i) begin
          // Nothing outstanding or a response arrived
          wdog_q <= '0;
        end else if (wdog_q != wdog_t'(TIMEOUT-1)) begin
          // Outstanding transaction with no response
          wdog_q <= wdog_q + 1'b1;
        end
      end
    end
  end

endmodule
