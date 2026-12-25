package world.staza.app.shell

import androidx.annotation.StringRes
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Timeline
import androidx.compose.ui.graphics.vector.ImageVector
import world.staza.app.R

enum class TopLevelDestination(
    val route: String,
    @param:StringRes val label: Int,
    val icon: ImageVector,
) {
    World("world", R.string.nav_world, Icons.Filled.Public),
    Activities("activities", R.string.nav_activities, Icons.Filled.Timeline),
    Profile("profile", R.string.nav_profile, Icons.Filled.Person),
}

const val ADD_ACTIVITY_ROUTE = "add_activity"
