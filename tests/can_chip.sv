`timescale 1ns/1ps
// 按寄存器行为模拟两片独立的 MCP2515，收到 RTS 时解析帧并生成应答。
module can_chip #(parameter SIDE = 0) (
    input wire cs_n,
    input wire sck,
    input wire mosi,
    output bit miso,
    output bit verified
);
    bit [7:0] regs [0:255];
    bit [7:0] incoming, outgoing, opcode, addr, mask;
    integer index, phase;
    bit [10:0] identifier;

    task automatic queue_rx(
        input [10:0] id,
        input [63:0] bytes
    );
        begin
            regs['h61] = id >> 3;
            regs['h62] = id << 5;
            regs['h65] = 8;
            for (integer j = 0; j < 8; j = j + 1) regs['h66+j] = bytes[j*8 +: 8];
            regs['h2c] = 1;
        end
    endtask

    initial begin
        phase = 0;
        forever begin
            @(negedge cs_n);
            index = 0;
            outgoing = 0;
            while (!cs_n) begin
                // 等待下一个字节的第一上升沿，允许芯片在字节边界释放片选。
                miso = outgoing[7];
                @(posedge sck or posedge cs_n);
                if (!cs_n) begin
                    incoming = mosi;
                    @(negedge sck);
                    for (integer i = 6; i >= 0; i = i - 1) begin
                        miso = outgoing[i];
                        @(posedge sck);
                        incoming = {incoming[6:0], mosi};
                        @(negedge sck);
                    end
                    if (index == 0) opcode = incoming;
                    else if (index == 1) addr = incoming;
                    else if (opcode == 2) begin
                        regs[addr] = incoming;
                        if (addr == 15) regs[14] = incoming;
                        addr = addr + 1;
                    end else if (opcode == 3) addr = addr + 1;
                    else if (opcode == 5 && index == 2) mask = incoming;
                    else if (opcode == 5) regs[addr] = (regs[addr] & ~mask) | (incoming & mask);
                    outgoing = opcode == 3 ? regs[addr] : 0;
                    index = index + 1;
                end
            end
            if (opcode == 'h81) begin
                identifier = {regs['h31], regs['h32][7:5]};
                if (regs['h2a] != SIDE) $fatal(1, "bit timing");
                if (SIDE == 0 && phase == 0) begin
                    if (identifier != 'h705 || regs['h36] != 0) $fatal(1, "boot");
                    queue_rx('h605, 'h604140);
                end else if (SIDE == 0) begin
                    if (identifier != 'h585 || regs['h36] != 'h4b || regs['h3a] != 'h40)
                        $fatal(1, "local response");
                    verified = 1;
                end else if (phase == 0) begin
                    if (identifier != 'h602 || regs['h36] != 'h2f || regs['h3a] != 1)
                        $fatal(1, "mode write");
                    queue_rx('h582, 'h606060);
                end else begin
                    if (identifier != 'h602 || regs['h36] != 'h40 || regs['h37] != 'h41)
                        $fatal(1, "status read");
                    queue_rx('h582, 'h270060414b);
                    verified = 1;
                end
                phase = phase + 1;
            end
        end
    end
endmodule
