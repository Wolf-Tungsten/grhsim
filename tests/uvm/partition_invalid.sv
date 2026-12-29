module real_port(input real data);
endmodule
module bidirectional(inout wire bus);
endmodule
module type_param #(parameter type T = bit)(input T data);
endmodule
module partition_invalid;
    real data;
    bit valid;
    wire bus;
    real_port non_integral(data);
    bidirectional both(bus);
    type_param typed(valid);
endmodule
