@echo off
setlocal
set APP_HOME=%~dp0
set WRAPPER_JAR=%APP_HOME%gradle\wrapper\gradle-wrapper.jar

if not exist "%WRAPPER_JAR%" (
  where flutter >nul 2>nul
  if errorlevel 1 (
    echo Gradle wrapper JAR is missing. Install Flutter, then run ..\build_android.sh once.
    exit /b 1
  )
  set TEMP_SEED=%TEMP%\mafix_wrapper_seed
  if exist "%TEMP_SEED%" rmdir /s /q "%TEMP_SEED%"
  flutter create --platforms=android --org com.mafix.studio --project-name wrapper_seed "%TEMP_SEED%"
  if errorlevel 1 exit /b 1
  copy /y "%TEMP_SEED%\android\gradle\wrapper\gradle-wrapper.jar" "%WRAPPER_JAR%" >nul
  rmdir /s /q "%TEMP_SEED%"
)

if defined JAVA_HOME (
  set JAVA_EXE=%JAVA_HOME%\bin\java.exe
) else (
  set JAVA_EXE=java.exe
)
"%JAVA_EXE%" -classpath "%WRAPPER_JAR%" org.gradle.wrapper.GradleWrapperMain %*
set EXIT_CODE=%ERRORLEVEL%
endlocal & exit /b %EXIT_CODE%
