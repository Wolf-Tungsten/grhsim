module progress_check;
    bit release_signal;
    initial begin
        if ($test$plusargs("DEADLOCK")) wait (release_signal);
        else forever #0;
    end
endmodule
