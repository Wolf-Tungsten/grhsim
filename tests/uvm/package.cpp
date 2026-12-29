#include "svvm/edge_vm.hpp"

#include <array>
#include <iostream>
#include <stdexcept>

using namespace wolvrix::svvm;

int main(int argc, char** argv) {
    try {
        if (argc != 2)
            throw std::runtime_error("expected path to uvm_pkg.sv");
        const std::filesystem::path package[] = {argv[1]};
        const Port ports[] = {{"clk", Direction::Clock, 1}, {"choice", Direction::Sample, 2},
                              {"matched", Direction::Drive, 1}, {"observed", Direction::Drive, 32},
                              {"first_id", Direction::Drive, 32}, {"second_id", Direction::Drive, 32},
                              {"name_ok", Direction::Drive, 1}};
        EdgeVm vm(R"(
            module tb(input var bit clk, input var bit [1:0] choice,
                      output bit matched, output int observed, first_id, second_id, output bit name_ok);
                class packet extends uvm_pkg::uvm_object;
                    function new(string name);
                        super.new(name);
                    endfunction
                endclass
                initial begin
                    automatic packet first = new("request");
                    automatic packet second = new("response");
                    automatic uvm_pkg::uvm_object obj = first;
                    automatic string label;
                    first_id = obj.get_inst_id();
                    second_id = second.get_inst_id();
                    label = obj.get_name();
                    name_ok = label == "request";
                    @(negedge clk);
                    obj.set_name("renamed");
                    label = first.get_name();
                    if (label != "renamed") name_ok = 0;
                    label = second.get_name();
                    if (label != "response") name_ok = 0;
                end
                initial begin
                    automatic uvm_pkg::uvm_objection_context_object ctx = new();
                    ctx.count = 17;
                    observed = ctx.count;
                    @(negedge clk);
                    ctx.clear();
                    observed = ctx.count;
                end
                task automatic sample();
                    string pattern;
                    @(posedge clk);
                    if (choice == 0) pattern = "env.agent";
                    else if (choice == 1) pattern = "env.*";
                    else if (choice == 2) pattern = "/env/";
                    else pattern = "";
                    @(negedge clk);
                    matched = uvm_pkg::uvm_has_wildcard(pattern);
                endtask
                initial forever sample();
            endmodule
        )", "package.sv", ports, package);
        std::array<std::uint64_t, std::size(ports)> values{};
        vm.resume(Event::Start, values);
        if (values[3] != 17)
            throw std::runtime_error("objection context write failed");
        for (unsigned choice : {1, 3, 2, 0, 1}) {
            values[0] = 1;
            values[1] = choice;
            vm.resume(Event::Rising, values);
            values[0] = 0;
            if (vm.resume(Event::Falling, values) || values[2] != (choice == 1 || choice == 2))
                throw std::runtime_error("uvm_has_wildcard mismatch for " + std::to_string(choice));
            if (values[3] != 0)
                throw std::runtime_error("uvm_objection_context_object.clear failed");
            if (values[5] != values[4] + 1 || !values[6])
                throw std::runtime_error("uvm_object identity or name mismatch");
            std::cout << "uvm_has_wildcard choice=" << choice << " result=" << values[2] << '\n';
        }
        std::cout << "uvm_objection_context_object.clear count=17 -> 0\n";
        std::cout << "uvm_object IDs " << values[4] << ", " << values[5] << " and rename passed\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
