// Copyright (c) 2026 The kirimasim-uvm-template Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Reproduction of gap G1 in docs/notes/tool-gaps.md: kirimasim 0.6.2 to 0.7.4 refuse a slice as the argument of an open array.
// 0.7.5 passes it, and the results are the CRC-32C of the bytes 1, 2, 3 and of 2, 3, 4: f130f21e and dc76cef1.
module tb;
  import "DPI-C" function int unsigned probe_crc32c(input byte unsigned data[]);
  initial begin
    automatic byte unsigned data[4] = '{1, 2, 3, 4};
    $display("%h", probe_crc32c(data[0:2]));
    $display("%h", probe_crc32c(data[1:3]));
  end
endmodule
