// Bobi runs without a console window: Bobi is the whole UI.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    bobi_lib::run()
}
