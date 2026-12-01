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
// Design Name:    cv32e40s_obi_retry                                         //
// Project Name:   CV32E40S                                                   //
// Language:       SystemVerilog                                              //
//                                                                            //
// Description:    Retries a failed load once on the data OBI interface       //
////////////////////////////////////////////////////////////////////////////////

module cv32e40s_obi_retry
  import cv32e40s_pkg::*;
#(
  parameter int unsigned MAX_OUTSTANDING = 2
) (
  input logic clk,
  input logic rst_n,

  input logic enable_i,

  // Transaction request interface
  input logic          trans_valid_i,
  input obi_data_req_t trans_i,

  // OBI handshake signals
  input logic obi_gnt_i,
  input logic obi_rvalid_i,

  // Response status
  input logic resp_fail_i,
  input logic resp_no_retry_i,  // Handshake parity error

  // Control of the request channel
  output logic          block_o,        // Block new requests, do not accept them
  output logic          retry_req_o,    // Issue retry_trans_o instead of the incoming transaction
  output obi_data_req_t retry_trans_o,

  output logic retry_start_o  // Current response is dropped and a retry is issued
);

  // Outstanding transfers on the bus
  logic [$clog2(MAX_OUTSTANDING+1)-1:0] outstanding_q, outstanding_d;

  logic elig;           // Eligible load is outstanding
  logic retried;        // Retry already issued for the eligible load
  logic retry_pending;  // Retry request waiting for grant
  logic req_trans;      // Incoming transaction is passed on to the bus
  logic grant_trans;
  logic grant_elig;
  logic count_up, count_down;

  assign block_o       = elig | retry_pending;
  assign retry_req_o   = retry_pending;
  assign retry_start_o = obi_rvalid_i & elig & ~retried & resp_fail_i & ~resp_no_retry_i;

  assign req_trans   = trans_valid_i & ~block_o;
  assign grant_trans = req_trans & obi_gnt_i;
  assign grant_elig  = grant_trans & enable_i & ~trans_i.we
    & trans_i.integrity & (outstanding_q == '0);

  // Match the integrity FIFO counting
  assign count_up   = grant_trans | (retry_pending & obi_gnt_i);
  assign count_down = obi_rvalid_i & (outstanding_q != '0);

  always_comb begin
    unique case ({count_up, count_down})
      2'b01: begin
        outstanding_d = outstanding_q - 1'b1;
      end
      2'b10: begin
        outstanding_d = outstanding_q + 1'b1;
      end
      default: begin
        outstanding_d = outstanding_q;
      end
    endcase
  end

  always_ff @(posedge clk, negedge rst_n) begin
    if (~rst_n) begin
      outstanding_q <= '0;
      elig          <= 1'b0;
      retried       <= 1'b0;
      retry_pending <= 1'b0;
      retry_trans_o <= '0;
    end else begin
      outstanding_q <= outstanding_d;

      if (grant_elig) begin
        // New eligible load, hold its request
        elig    <= 1'b1;
        retried <= 1'b0;
        retry_trans_o <= trans_i;
      end else if (obi_rvalid_i & elig) begin
        if (retry_start_o) begin
          // Drop response and re-issue the load
          retried       <= 1'b1;
          retry_pending <= 1'b1;
        end else begin
          // Final response of the eligible load
          elig    <= 1'b0;
        end
      end

      if (retry_pending & obi_gnt_i) begin
        retry_pending <= 1'b0;
      end
    end
  end

endmodule
