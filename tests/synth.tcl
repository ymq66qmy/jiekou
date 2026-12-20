# Vivado batch synthesis only. No placement or board constraints.
set root [file dirname [file dirname [file normalize [info script]]]]
set part xc7a100tcsg324-1
if {[llength $argv]} {set part [lindex $argv 0]}
foreach {dir top} {
    w5500       w5500_socket
    canopen     canopen_dual
    can         can_link
    ethercat    lan9252
    spi         spi_sensor
    phy88e1111  mac_socket
} {
    create_project -in_memory -part $part
    # Compile only this interface to catch accidental cross-directory dependencies.
    read_verilog -sv [glob [file join $root $dir *.sv]]
    synth_design -top $top -part $part
    puts "PASS SYNTH $top"
    close_project
}
