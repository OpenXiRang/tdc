package Tdc;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import TdcRegs::*;

typedef struct {
  Bool fineTaps;
} TdcCfg;

interface TdcIfc#(numeric type aw, numeric type dw, numeric type channels);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

function Bit#(8) therm2bin(Bit#(16) th);
  Bit#(8) c = 0;
  for (Integer i = 0; i < 16; i = i + 1) c = c + zeroExtend(th[i]);
  return c;
endfunction

module mkTdc#(TdcCfg cfg)(TdcIfc#(aw, dw, channels))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  TdcRegsIfc#(aw, dw) r <- mkTdcRegs;

  Integer nCh = valueOf(channels);
  Vector#(channels, Reg#(Bit#(32))) coarseMem <- replicateM(mkConfigReg(0));
  Vector#(channels, Reg#(Bit#(8)))  fineMem   <- replicateM(mkConfigReg(0));
  Reg#(Bit#(32)) tickR   <- mkConfigReg(0);
  Reg#(Bit#(8))  hitCntR <- mkConfigReg(0);
  Reg#(Bool)     rdyR    <- mkConfigReg(False);

  Reg#(Bool)     hitP[2] <- mkCReg(2, False);
  Reg#(Bit#(32)) hitV[2] <- mkCReg(2, 0);

  Bit#(32) curC = 0;
  Bit#(8)  curF = 0;
  for (Integer i = 0; i < nCh; i = i + 1) begin
    if (r.ch_sel == fromInteger(i)) begin
      curC = coarseMem[i];
      curF = fineMem[i];
    end
  end

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nc16 = fromInteger(nCh);
    r.arch_id_in(32'h0600_0074);
    r.cap_in({ 15'b0, pack(cfg.fineTaps), nc16 });
    r.version_in(32'h0001_0000);
    r.coarse_ts_in(curC);
    r.fine_ts_in(cfg.fineTaps ? zeroExtend(curF) : 0);
    r.sts_in({ 16'b0, hitCntR, 6'b0, pack(rdyR), pack(rdyR) });
  endrule

  rule step_tdc;
    if (r.ctrl[2] == 1'b1) begin
      tickR <= 0; hitCntR <= 0; rdyR <= False;
    end else begin
      if (r.ctrl[0] == 1'b1) tickR <= tickR + 1;
      if (hitP[0]) begin
        hitP[0] <= False;
        Bit#(8) ch = hitV[0][7:0];
        Bit#(8) ft = cfg.fineTaps ? therm2bin(hitV[0][23:8]) : 0;
        for (Integer i = 0; i < nCh; i = i + 1) begin
          if (ch == fromInteger(i)) begin
            coarseMem[i] <= tickR;
            fineMem[i]   <= ft;
          end
        end
        hitCntR <= hitCntR + 1;
        rdyR    <= True;
      end
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h08 && r.ctrl[0] == 1'b1) begin
        hitP[1] <= True;
        hitV[1] <= truncate(req.wdata);
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = rdyR && (r.ctrl[1] == 1'b1);
endmodule

endpackage
