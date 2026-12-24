import com.android.build.gradle.AppExtension

val android = project.extensions.getByType(AppExtension::class.java)

android.apply {
    flavorDimensions("environment")

    productFlavors {
        create("production") {
            dimension = "environment"
            applicationId = "com.example.guarded"
            resValue(type = "string", name = "app_name", value = "My App")
        }
        create("staging") {
            dimension = "environment"
            applicationId = "com.example.guarded.staging"
            resValue(type = "string", name = "app_name", value = "My App Staging")
        }
    }

    buildFeatures.resValues = true
}