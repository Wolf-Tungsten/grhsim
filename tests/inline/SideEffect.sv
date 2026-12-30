module SideEffect(input logic data, output logic result, output logic saved);
    function automatic logic update(input logic value);
        saved = value;
        update = ~value;
    endfunction
    assign result = update(data);
endmodule
