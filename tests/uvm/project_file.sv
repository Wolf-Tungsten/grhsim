module project_file;
    initial begin
        string path;
        int fd;
        if (!$value$plusargs("OUTPUT=%s", path)) $fatal(1, "missing output path");
        fd = $fopen(path, "w");
        if (!fd) $fatal(1, "open failed");
        $fwrite(fd, "value=%0d", 42);
        $fflush(fd);
        $fclose(fd);
        fd = $fopen(path, "a+");
        if (!fd) $fatal(1, "append failed");
        $fdisplay(fd, " %s", "ok");
        $fclose(fd);
        $finish;
    end
endmodule
