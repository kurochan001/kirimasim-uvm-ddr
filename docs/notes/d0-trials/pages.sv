// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Trial 2 of step D0: ways to hold the content of a DRAM. Each one writes WORDS words of 16 bits and reads them
// back. A page is one row of a bank, 1024 words. SPREAD pages are in use, and the order goes from page to page.
// The macros of the same names set the three parameters.
`ifndef FORM
  `define FORM 2
`endif
`ifndef WORDS
  `define WORDS 100000
`endif
`ifndef SPREAD
  `define SPREAD 512
`endif
module tb #(parameter int FORM = `FORM, WORDS = `WORDS, SPREAD = `SPREAD);
  class page_object;
    logic [15:0] word [1024];
  endclass

  logic [15:0]       flat [bit [28:0]];                 // 0: one entry for each word
  logic [15:0]       nested [bit [18:0]][bit [9:0]];    // 1: a page is an associative array
  page_object        objects [bit [18:0]];              // 2: a page is an object with an array of a fixed size
  logic [15:0]       dynamic [bit [18:0]][];            // 3: a page is a dynamic array
  logic [16383:0]    packed_page [bit [18:0]];          // 4: a page is one wide vector
  int                number [bit [18:0]];               // 5: the number of the page in one large array
  logic [15:0]       store [];
  int                pages = 0, checks = 0;

  function automatic void put(bit [18:0] page, bit [9:0] col, logic [15:0] value);
    case (FORM)
      0: flat[{page, col}] = value;
      1: nested[page][col] = value;
      2: begin if (!objects.exists(page)) begin automatic page_object fresh = new; objects[page] = fresh; end objects[page].word[col] = value; end
      3: begin if (!dynamic.exists(page)) dynamic[page] = new[1024]; dynamic[page][col] = value; end
      4: packed_page[page][16*col +: 16] = value;
      5: begin
        if (!number.exists(page)) begin
          if (1024 * pages >= store.size()) store = new[store.size() == 0 ? 65536 : 2 * store.size()](store);
          number[page] = pages; pages++;
        end
        store[1024 * number[page] + int'(col)] = value;
      end
    endcase
  endfunction

  function automatic logic [15:0] get(bit [18:0] page, bit [9:0] col);
    case (FORM)
      0: return flat[{page, col}];
      1: return nested[page][col];
      2: return objects[page].word[col];
      3: return dynamic[page][col];
      4: return packed_page[page][16*col +: 16];
      default: return store[1024 * number[page] + int'(col)];
    endcase
  endfunction

  // Word n: bursts of 8 words, and the next burst is in another page
  function automatic bit [28:0] place(int n);
    automatic int burst = n / 8;
    return {19'((burst % SPREAD) * 37), 10'(8 * (burst / SPREAD) + n % 8)};
  endfunction

  initial begin
    for (int n = 0; n < WORDS; n++) begin automatic bit [28:0] at = place(n); put(at[28:10], at[9:0], 16'(n * 40503)); end
    for (int n = 0; n < WORDS; n++) begin
      automatic bit [28:0] at = place(n);
      if (get(at[28:10], at[9:0]) !== 16'(n * 40503)) $error("word %0d of the form %0d is wrong", n, FORM);
      checks++;
    end
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
