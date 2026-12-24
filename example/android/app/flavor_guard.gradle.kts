// Written by flavor_guard setup. Makes native keys available as ${NAME} in
// AndroidManifest.xml. `flavor_guard` writes the files this reads.
import com.android.build.gradle.AppExtension

project.extensions.getByType(AppExtension::class.java).productFlavors.all {
    val keys = rootProject.file("../.dart_tool/flavor_guard/$name.native.json")
    if (keys.exists()) {
        (groovy.json.JsonSlurper().parse(keys, "UTF-8") as Map<*, *>).forEach { (key, value) ->
            manifestPlaceholders[key.toString()] = value.toString()
        }
    }
}
