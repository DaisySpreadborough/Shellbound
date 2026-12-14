#include "sdl_wheels.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static shellbound::SdlWheels *wheels_singleton = nullptr;

static void initialize_shellbound_wheels(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_CORE) {
		// Runs before Godot opens its joypads, so it can hand wheels over to us.
		shellbound::SdlWheels::early_init();
		return;
	}
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(shellbound::SdlWheels);
	wheels_singleton = memnew(shellbound::SdlWheels);
	Engine::get_singleton()->register_singleton("SdlWheels", wheels_singleton);
}

static void uninitialize_shellbound_wheels(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		Engine::get_singleton()->unregister_singleton("SdlWheels");
		memdelete(wheels_singleton);
		wheels_singleton = nullptr;
	} else if (p_level == MODULE_INITIALIZATION_LEVEL_CORE) {
		shellbound::SdlWheels::early_shutdown();
	}
}

extern "C" {
GDExtensionBool GDE_EXPORT shellbound_wheels_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_shellbound_wheels);
	init_obj.register_terminator(uninitialize_shellbound_wheels);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_CORE);
	return init_obj.init();
}
}
