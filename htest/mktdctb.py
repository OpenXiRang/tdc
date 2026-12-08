"""TDC behavioral testbench: coarse timer progression, thermometer-to-binary fine taps, IRQ."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
ch = int(k.get("channels", 4))
ft = bool(k.get("fineTaps", True))

(out / f"Tdc{label}Tb.bsv").write_text(f'''package Tdc{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Tdc::*;

(* synthesize *)
module mkTdc{label}Tb(Empty);
  TdcIfc#(8, 32, {ch}) dut <- mkTdc(TdcCfg {{ fineTaps: {str(ft).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h3, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'd1, wstrb: 4'hF }});
      end
      5: begin
        // ch=1, thermometer = 0x00FF -> fine_ts = 8
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'h00_00FF_01, wstrb: 4'hF }});
      end
      8: begin
        let ct <- dut.regs.access(RegReq {{ addr: 8'h0C, write: False, wdata: 0, wstrb: 4'hF }});
        let ft <- dut.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || ct.rdata < 4 || ({str(ft).title()} && ft.rdata != 8)) begin
          $display("FAIL tdc ct=%0d ft=%0d irq=%b", ct.rdata, ft.rdata, irqObs);
          failNow = True;
        end
      end
      default: if (step >= 10) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS TdcTb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
