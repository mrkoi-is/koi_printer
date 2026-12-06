// 所有子项目的 Maven 仓库配置
allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// 统一重定向输出构建目录至根项目的 ../../build 目录
val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

// 注册清理缓存与构建目录的 task
tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
