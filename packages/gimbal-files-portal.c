#include <gtk/gtk.h>

// Run before GTK initialization in the prebuilt picker process.
__attribute__((constructor))
static void disable_gtk_portals(void)
{
    gtk_disable_portals();
}
