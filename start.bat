@echo off
rem ============================================================================
rem  SoundBridge AI - one-click launcher for the API server, the audio listener
rem  and the app in Microsoft Edge.
rem
rem  First run : finds Python, creates both virtual environments, installs the
rem              packages, checks the speech model, initialises the database,
rem              fetches the app's Flutter packages, opens the firewall port,
rem              then starts everything.
rem  Later runs: skips setup unless the requirements changed, then starts.
rem
rem    start.bat            set up if needed, start, press a key to stop
rem    start.bat --setup    run the setup steps again
rem    start.bat --stop     stop the windows started by this launcher
rem    start.bat --no-wait  start and return without waiting for a key press
rem
rem  Settings live in soundbridge.config, created on the first run.
rem  The app opens in Edge as a debug build inside a phone frame, already pointed
rem  at the local API server. The app on a real phone is installed separately.
rem ============================================================================
setlocal EnableExtensions EnableDelayedExpansion

rem Bump when the setup steps change so existing installs re-run setup once.
set "LAUNCHER_VERSION=2"

set "SELF=%~f0"
set "ROOT=%~dp0"
set "ROOT_NOSLASH=%ROOT:~0,-1%"
set "STATE=%ROOT%.soundbridge"
set "LOG=%STATE%\setup.log"
set "MARKER=%STATE%\setup.done"
set "CONFIG=%ROOT%soundbridge.config"
set "API_DIR=%ROOT%flask_api"
set "LST_DIR=%ROOT%python_listener"
set "APP_DIR=%ROOT%flutter_app"
set "API_PY=%API_DIR%\venv\Scripts\python.exe"
set "LST_PY=%LST_DIR%\venv\Scripts\python.exe"
set "MODEL_NAME=vosk-model-en-us-0.22"
set "MODEL_DIR=%ROOT%%MODEL_NAME%"
set "MODEL_URL=https://alphacephei.com/vosk/models/%MODEL_NAME%.zip"
set "MODEL_ZIP=%ROOT%%MODEL_NAME%.zip"
set "API_START_TIMEOUT=45"
rem Loading the speech model takes about 45 s and 7.5 GB of memory.
set "LISTENER_START_TIMEOUT=180"
rem Written by the API and listener windows when they exit with an error.
set "API_EXIT_FILE=%STATE%\api.exit"
set "LST_EXIT_FILE=%STATE%\listener.exit"
rem Written by audio_listener.py once the model is loaded and the mic is open.
set "LST_READY_FILE=%STATE%\listener.ready"

rem System tools are called with an explicit .exe, and PowerShell by full path,
rem so a stray powershell.bat or similar earlier on PATH cannot hijack them.
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

rem Read by the PowerShell helpers, which cannot see batch-only variables.
set "SB_SELF=%SELF%"
set "SB_LOG=%LOG%"
set "SB_API_EXIT=%API_EXIT_FILE%"
set "SB_LISTENER_EXIT=%LST_EXIT_FILE%"
set "SB_LISTENER_READY_FILE=%LST_READY_FILE%"

cd /d "%ROOT%"

rem Service windows re-enter this script with: __soundbridge_service api / listener
if "%~1"=="__soundbridge_service" goto :service_dispatch

set "FORCE_SETUP="
set "NO_WAIT="
set "MODE=start"
set "SETUP_RAN="

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="--setup"   (set "FORCE_SETUP=1" & shift & goto :parse_args)
if /i "%~1"=="--stop"    (set "MODE=stop" & shift & goto :parse_args)
if /i "%~1"=="--no-wait" (set "NO_WAIT=1" & shift & goto :parse_args)
if /i "%~1"=="--help" goto :usage
if /i "%~1"=="-h" goto :usage
if "%~1"=="/?" goto :usage
echo.
echo  Unknown option: %~1
call :usage
exit /b 2

:args_done
title SoundBridge AI - Launcher
echo.
echo  ==========================================================
echo    SoundBridge AI launcher
echo  ==========================================================

if not exist "%API_DIR%\app.py" goto :bad_location
if not exist "%LST_DIR%\audio_listener.py" goto :bad_location

if "%MODE%"=="stop" goto :do_stop

call :load_config || goto :abort

call :needs_setup
if defined SETUP_REASON (
    echo.
    echo  Setup required: !SETUP_REASON!
    echo  The first setup downloads a few hundred MB of Python packages and can take 5-10 minutes.
    set "SETUP_RAN=1"
    call :run_setup || goto :abort
) else (
    echo.
    echo  Setup already complete - skipping. Run "start.bat --setup" to redo it.
)

rem ---------------------------------------------------------------------------
rem  Launch
rem ---------------------------------------------------------------------------
echo.
echo  Starting SoundBridge AI
if not defined SETUP_RAN (call :ensure_model || goto :abort)

call :stop_services
if not "%STOPPED%"=="0" call :ok "Closed %STOPPED% SoundBridge window(s) left over from an earlier run"

call :check_port || goto :abort
call :ensure_firewall

if not exist "%STATE%" mkdir "%STATE%" 2>nul
del /q "%API_EXIT_FILE%" >nul 2>&1
echo        ..    Starting API server, waiting up to %API_START_TIMEOUT% seconds for it to respond
start "SoundBridge AI - API server" cmd.exe /c ""%SELF%" __soundbridge_service api"
call :wait_api
if errorlevel 2 goto :api_crashed
if errorlevel 1 goto :api_failed
call :ok "API server is up on port %API_PORT%"

rem The app build starts only after the listener is up: running both at once
rem can exhaust memory and make the speech model fail to load.
del /q "%LST_EXIT_FILE%" "%LST_READY_FILE%" >nul 2>&1
echo        ..    Starting audio listener, waiting up to %LISTENER_START_TIMEOUT% seconds while it loads the speech model
start "SoundBridge AI - Audio listener" cmd.exe /c ""%SELF%" __soundbridge_service listener"
set "LST_STATUS=started"
call :wait_listener
if errorlevel 2 goto :listener_crashed
if errorlevel 1 goto :listener_slow
call :ok "Audio listener is listening"
goto :listener_done
:listener_crashed
set "LST_STATUS=failed"
call :warn "The audio listener stopped while starting. Read the error in its window."
echo              If it could not load the speech model, too little free memory is the
echo              usual cause: the model needs about 7.5 GB while it loads. Close other
echo              programs, then run start.bat again.
goto :listener_done
:listener_slow
set "LST_STATUS=slow"
call :warn "The audio listener is still loading after %LISTENER_START_TIMEOUT% seconds - continuing anyway."
:listener_done

call :start_app

call :find_lan_ip
call :summary

if defined NO_WAIT exit /b 0
echo.
echo  Press any key to STOP SoundBridge AI.
echo  Closing this window instead leaves it running; "start.bat --stop" stops it later.
pause >nul
call :stop_services
echo.
echo  Stopped %STOPPED% SoundBridge window(s).
exit /b 0

:api_crashed
call :error "The API server stopped while starting up."
echo    Read the error in the "SoundBridge AI - API server" window,
echo    and see %API_DIR%\api_server.log for details.
goto :abort

:api_failed
call :error "The API server did not respond within %API_START_TIMEOUT% seconds."
echo    Read the error in the "SoundBridge AI - API server" window,
echo    and see %API_DIR%\api_server.log for details.
goto :abort

:do_stop
call :stop_services
echo.
if "%STOPPED%"=="0" goto :do_stop_none
echo  Stopped %STOPPED% SoundBridge window(s).
exit /b 0
:do_stop_none
echo  No running SoundBridge windows were found.
exit /b 0

:bad_location
call :error "start.bat must stay in the SoundBridge AI project folder, next to flask_api and python_listener."
goto :abort

:abort
echo.
echo  SoundBridge AI did not start. Fix the problem above, then run start.bat again.
if defined SETUP_RAN if exist "%LOG%" echo  Full setup log: %LOG%
if not defined NO_WAIT pause
exit /b 1

:usage
echo.
echo  Usage: start.bat [--setup] [--stop] [--no-wait]
echo.
echo    no option   Set up on the first run, start SoundBridge AI, press a key to stop.
echo    --setup     Run the setup steps again, for example after a failed install.
echo    --stop      Stop the API server, listener and app windows started by this launcher.
echo    --no-wait   Start everything and exit, leaving the services running.
echo.
echo  Settings: soundbridge.config, next to start.bat.
exit /b 0

rem ===========================================================================
rem  Service windows
rem ===========================================================================
:service_dispatch
call :load_config || (pause & exit /b 1)
set "PYTHONUNBUFFERED=1"
set "PYTHONUTF8=1"
set "NO_PROXY=127.0.0.1,localhost"
if /i "%~2"=="api" goto :service_api
if /i "%~2"=="listener" goto :service_listener
if /i "%~2"=="app" goto :service_app
echo Unknown service: %~2
pause
exit /b 1

:service_api
title SoundBridge AI - API server - port %API_PORT%
cd /d "%API_DIR%"
set "HOST=0.0.0.0"
set "PORT=%API_PORT%"
"%API_PY%" app.py
set "RC=%errorlevel%"
if not "%RC%"=="0" (> "%API_EXIT_FILE%" echo %RC%)
call :service_exit "API server" %RC%
exit /b

:service_listener
title SoundBridge AI - Audio listener
cd /d "%LST_DIR%"
set "LST_ARGS=--api http://127.0.0.1:%API_PORT%/api/audio_event --threshold %SOUND_THRESHOLD%"
if defined MIC_DEVICE set "LST_ARGS=%LST_ARGS% --device %MIC_DEVICE%"
if "%LISTENER_DEBUG%"=="1" set "LST_ARGS=%LST_ARGS% --debug"
"%LST_PY%" audio_listener.py %LST_ARGS%
set "RC=%errorlevel%"
if not "%RC%"=="0" (> "%LST_EXIT_FILE%" echo %RC%)
call :service_exit "Audio listener" %RC%
exit /b

:service_app
rem SB_FLUTTER and SB_WEB_PORT come from the launcher, see :start_app.
title SoundBridge AI - App in Edge
cd /d "%APP_DIR%"
set "APP_ARGS=run -d edge --dart-define=SB_API_HOST=127.0.0.1 --dart-define=SB_API_PORT=%API_PORT%"
if defined SB_WEB_PORT set "APP_ARGS=%APP_ARGS% --web-port %SB_WEB_PORT%"
echo.
echo  Building the SoundBridge app for Edge - the first build takes a minute or two.
echo  It connects to the API server at 127.0.0.1:%API_PORT% by itself.
echo  Keys in this window: r = hot reload, R = hot restart, q = quit.
echo.
call "%SB_FLUTTER%" %APP_ARGS%
call :service_exit "App in Edge" %errorlevel%
exit /b

:service_exit
echo.
if "%~2"=="0" (echo  %~1 stopped. & exit /b 0)
echo  [ERROR] %~1 stopped unexpectedly with exit code %~2. See the messages above.
echo  Fix the problem, then run start.bat again.
pause
exit /b %~2

rem ===========================================================================
rem  Configuration
rem ===========================================================================
:load_config
if not exist "%CONFIG%" call :write_default_config || exit /b 1
set "API_PORT=5000"
set "MIC_DEVICE="
set "SOUND_THRESHOLD=0.02"
set "LISTENER_DEBUG=0"
set "CONFIGURE_FIREWALL=1"
set "OPEN_APP_IN_EDGE=1"
set "APP_WEB_PORT=8090"
for /f "usebackq eol=# tokens=1,* delims==" %%A in ("%CONFIG%") do (
    set "_K=%%A"
    set "_V=%%B"
    set "_K=!_K: =!"
    if defined _V set "_V=!_V: =!"
    for %%K in (API_PORT MIC_DEVICE SOUND_THRESHOLD LISTENER_DEBUG CONFIGURE_FIREWALL OPEN_APP_IN_EDGE APP_WEB_PORT) do if /i "!_K!"=="%%K" set "%%K=!_V!"
)
call :is_uint "%API_PORT%" || (call :error "API_PORT in soundbridge.config must be a whole number, got: %API_PORT%" & exit /b 1)
if %API_PORT% LSS 1 (call :error "API_PORT in soundbridge.config must be between 1 and 65535." & exit /b 1)
if %API_PORT% GTR 65535 (call :error "API_PORT in soundbridge.config must be between 1 and 65535." & exit /b 1)
if defined MIC_DEVICE call :is_uint "%MIC_DEVICE%" || (call :error "MIC_DEVICE in soundbridge.config must be empty or a device number, got: %MIC_DEVICE%" & exit /b 1)
echo %SOUND_THRESHOLD%| findstr.exe /R /X "[0-9.][0-9.]*" >nul || (call :error "SOUND_THRESHOLD in soundbridge.config must be a number such as 0.02." & exit /b 1)
if not "%LISTENER_DEBUG%"=="0" if not "%LISTENER_DEBUG%"=="1" (call :error "LISTENER_DEBUG in soundbridge.config must be 0 or 1." & exit /b 1)
if not "%CONFIGURE_FIREWALL%"=="0" if not "%CONFIGURE_FIREWALL%"=="1" (call :error "CONFIGURE_FIREWALL in soundbridge.config must be 0 or 1." & exit /b 1)
if not "%OPEN_APP_IN_EDGE%"=="0" if not "%OPEN_APP_IN_EDGE%"=="1" (call :error "OPEN_APP_IN_EDGE in soundbridge.config must be 0 or 1." & exit /b 1)
call :is_uint "%APP_WEB_PORT%" || (call :error "APP_WEB_PORT in soundbridge.config must be a whole number, got: %APP_WEB_PORT%" & exit /b 1)
if %APP_WEB_PORT% LSS 1 (call :error "APP_WEB_PORT in soundbridge.config must be between 1 and 65535." & exit /b 1)
if %APP_WEB_PORT% GTR 65535 (call :error "APP_WEB_PORT in soundbridge.config must be between 1 and 65535." & exit /b 1)
if %APP_WEB_PORT% EQU %API_PORT% (call :error "APP_WEB_PORT and API_PORT in soundbridge.config must be different." & exit /b 1)
exit /b 0

:write_default_config
(
echo # SoundBridge AI launcher settings - read by start.bat every time it starts.
echo # Format is KEY=value with no spaces. Lines starting with # are ignored.
echo.
echo # Port for the API server. Enter the same port in the phone app.
echo API_PORT=5000
echo.
echo # Microphone device number. Leave empty to use the Windows default microphone.
echo # The listener window prints the available devices and their numbers at startup.
echo MIC_DEVICE=
echo.
echo # Minimum sound level, 0 to 1, before audio is processed. Lower is more sensitive.
echo SOUND_THRESHOLD=0.02
echo.
echo # Set to 1 to show a live audio level meter and partial transcripts in the listener window.
echo LISTENER_DEBUG=0
echo.
echo # Set to 1 to let start.bat add a Windows Firewall rule so phones on your WiFi can connect.
echo # Windows asks for administrator permission once. Set to 0 to manage the firewall yourself.
echo CONFIGURE_FIREWALL=1
echo.
echo # Set to 1 to also open the app in Microsoft Edge, inside a phone frame and already
echo # connected to this PC's API server. Needs the Flutter SDK. Set to 0 to skip it.
echo OPEN_APP_IN_EDGE=1
echo.
echo # Local port for the app in Edge. Keep it fixed so the app remembers its settings.
echo APP_WEB_PORT=8090
) > "%CONFIG%" 2>nul
if not exist "%CONFIG%" (call :error "Could not create %CONFIG%" & exit /b 1)
call :ok "Created default settings file soundbridge.config"
exit /b 0

:is_uint
set "_N=%~1"
if not defined _N exit /b 1
for /f "delims=0123456789" %%X in ("%_N%") do exit /b 1
exit /b 0

rem ===========================================================================
rem  Setup detection
rem ===========================================================================
:needs_setup
set "SETUP_REASON="
call :compute_fingerprint
if defined FORCE_SETUP (set "SETUP_REASON=requested with --setup" & exit /b 0)
if not exist "%MARKER%" (set "SETUP_REASON=first run" & exit /b 0)
if not exist "%API_PY%" (set "SETUP_REASON=the API server environment is missing" & exit /b 0)
if not exist "%LST_PY%" (set "SETUP_REASON=the listener environment is missing" & exit /b 0)
set "STORED_FP="
set /p STORED_FP=<"%MARKER%"
if not "%STORED_FP%"=="%FINGERPRINT%" (set "SETUP_REASON=requirements or launcher changed since the last setup" & exit /b 0)
"%API_PY%" -c "import sys" >nul 2>&1 || (set "SETUP_REASON=the API server environment is broken" & exit /b 0)
"%LST_PY%" -c "import sys" >nul 2>&1 || (set "SETUP_REASON=the listener environment is broken" & exit /b 0)
exit /b 0

:compute_fingerprint
call :hash_file "%API_DIR%\requirements.txt" H_API
call :hash_file "%LST_DIR%\requirements.txt" H_LST
set "FINGERPRINT=launcher%LAUNCHER_VERSION%-%H_API%-%H_LST%"
exit /b 0

:hash_file
set "%~2=missing"
if not exist "%~1" exit /b 0
set "_H="
for /f "skip=1 delims=" %%H in ('certutil.exe -hashfile "%~1" SHA256 2^>nul') do if not defined _H set "_H=%%H"
if defined _H set "%~2=!_H: =!"
exit /b 0

rem ===========================================================================
rem  Setup
rem ===========================================================================
:run_setup
if not exist "%STATE%" mkdir "%STATE%" 2>nul
if not exist "%STATE%" (call :error "Could not create %STATE%" & exit /b 1)
> "%LOG%" echo SoundBridge AI setup log - started %DATE% %TIME%
for %%F in ("%API_DIR%\requirements.txt" "%LST_DIR%\requirements.txt") do if not exist "%%~F" (call :error "Missing %%~F - the project folder is incomplete." & exit /b 1)

call :step 1 5 "Speech recognition model"
call :ensure_model || exit /b 1

call :step 2 5 "API server environment - flask_api\venv"
call :setup_component "%API_DIR%" || exit /b 1

call :step 3 5 "Audio listener environment - python_listener\venv"
call :setup_component "%LST_DIR%" || exit /b 1

call :step 4 5 "Self-test and database"
call :verify_api || exit /b 1
call :verify_listener || exit /b 1

call :step 5 5 "App for Edge - flutter_app"
call :setup_app

call :compute_fingerprint
> "%MARKER%" echo %FINGERPRINT%
>> "%LOG%" echo Setup finished %DATE% %TIME%
echo.
echo  Setup complete. Later runs skip straight to starting SoundBridge AI.
exit /b 0

:step
echo.
echo  [%~1/%~2] %~3
exit /b 0

rem --- Python ----------------------------------------------------------------
:find_python
set "PY_EXE="
set "PY_VER="
set "PY_REJECTED="
for %%V in (3.13 3.12 3.11) do if not defined PY_EXE call :try_python py -%%V
if not defined PY_EXE call :try_python python
if not defined PY_EXE call :try_python python3
for %%V in (313 312 311) do if not defined PY_EXE call :try_python "%LOCALAPPDATA%\Programs\Python\Python%%V\python.exe"
for %%V in (313 312 311) do if not defined PY_EXE call :try_python "%ProgramFiles%\Python%%V\python.exe"
if defined PY_EXE goto :find_python_ok

if defined PY_REJECTED call :warn "Found Python %PY_REJECTED%, but SoundBridge needs Python 3.11, 3.12 or 3.13."
call :warn "No compatible Python installation was found."
where.exe winget >nul 2>&1 || goto :find_python_manual
choice.exe /C YN /M "             Install Python 3.13 now with winget"
if errorlevel 2 goto :find_python_manual
winget.exe install --exact --id Python.Python.3.13 --scope user --accept-package-agreements --accept-source-agreements
call :try_python "%LOCALAPPDATA%\Programs\Python\Python313\python.exe"
if defined PY_EXE goto :find_python_ok

:find_python_manual
call :error "Python 3.11, 3.12 or 3.13 is required."
echo    Install Python 3.13 from https://www.python.org/downloads/
echo    and tick "Add python.exe to PATH", then run start.bat again.
exit /b 1

:find_python_ok
call :ok "Python %PY_VER% - %PY_EXE%"
exit /b 0

:try_python
rem Asks one candidate interpreter for: OK or BAD, its full path, its version.
for /f "usebackq tokens=1-3 delims=|" %%A in (`call %* -c "import sys;v=sys.version_info;print(('OK' if (3,11)<=v[:2]<=(3,13) else 'BAD')+'|'+sys.executable+'|'+sys.version.split()[0])" 2^>nul`) do (
    if "%%A"=="OK" if exist "%%B" (set "PY_EXE=%%B" & set "PY_VER=%%C")
    if "%%A"=="BAD" set "PY_REJECTED=%%C"
)
exit /b 0

rem --- Virtual environment + packages ----------------------------------------
:setup_component
set "C_DIR=%~1"
set "C_VENV=%~1\venv"
set "C_PY=%~1\venv\Scripts\python.exe"
if not exist "%C_PY%" goto :sc_create
"%C_PY%" -c "import sys;sys.exit(0 if (3,11)<=sys.version_info[:2]<=(3,13) else 1)" >nul 2>&1
if not errorlevel 1 (call :ok "Using the existing virtual environment" & goto :sc_install)
call :warn "The existing virtual environment is broken or uses an unsupported Python - recreating it"
rmdir /s /q "%C_VENV%" >nul 2>&1
if exist "%C_VENV%" (call :error "Could not delete %C_VENV%. Close any program using it and run start.bat again." & exit /b 1)

:sc_create
if not defined PY_EXE call :find_python || exit /b 1
echo        ..    Creating virtual environment
>> "%LOG%" echo === Creating %C_VENV% with %PY_EXE%
"%PY_EXE%" -m venv "%C_VENV%" >> "%LOG%" 2>&1
if errorlevel 1 goto :sc_venv_failed
if not exist "%C_PY%" goto :sc_venv_failed

:sc_install
echo        ..    Installing packages from requirements.txt - the first run takes several minutes
>> "%LOG%" echo === pip install in %C_DIR%
"%C_PY%" -m pip install --disable-pip-version-check --no-input --progress-bar off --upgrade pip >> "%LOG%" 2>&1
if errorlevel 1 call :warn "Could not upgrade pip - continuing with the bundled version"
"%C_PY%" -m pip install --disable-pip-version-check --no-input --progress-bar off -r "%C_DIR%\requirements.txt" >> "%LOG%" 2>&1
if errorlevel 1 goto :sc_pip_failed
call :ok "Packages installed"
exit /b 0

:sc_venv_failed
call :show_tail "%LOG%"
call :error "Could not create the virtual environment in %C_VENV%."
exit /b 1

:sc_pip_failed
call :show_tail "%LOG%"
findstr.exe /C:"Failed to establish a new connection" /C:"getaddrinfo failed" /C:"Temporary failure in name resolution" "%LOG%" >nul 2>&1 && echo    Hint: no internet connection. Internet is only needed for this setup step.
findstr.exe /C:"No matching distribution found" "%LOG%" >nul 2>&1 && echo    Hint: a package has no build for this Python version. Use Python 3.11, 3.12 or 3.13.
call :error "Package installation failed in %C_DIR%."
exit /b 1

rem --- Self-tests ------------------------------------------------------------
:verify_api
>> "%LOG%" echo === API self-test
pushd "%API_DIR%"
"%API_PY%" -c "import eventlet, flask, flask_socketio, flask_cors, app; app.init_db(); print('API self-test OK, async_mode =', app.socketio.async_mode)" >> "%LOG%" 2>&1
set "RC=%errorlevel%"
popd
if not "%RC%"=="0" (call :show_tail "%LOG%" & call :error "The API server failed its self-test." & exit /b 1)
call :ok "API server packages load, database ready - flask_api\data\soundbridge.db"
exit /b 0

:verify_listener
>> "%LOG%" echo === Listener self-test
set "CHECK_OUT=%STATE%\listener_check.txt"
pushd "%LST_DIR%"
"%LST_PY%" -c "import pyaudio, vosk, requests, numpy, librosa, sklearn; from sound_classifier import SoundClassifier; c = SoundClassifier(); p = pyaudio.PyAudio(); n = sum(1 for i in range(p.get_device_count()) if p.get_device_info_by_index(i).get('maxInputChannels', 0) > 0); p.terminate(); print('SBCHECK', int(isinstance(c.model.classes_[0], str)), n)" > "%CHECK_OUT%" 2>&1
set "RC=%errorlevel%"
popd
type "%CHECK_OUT%" >> "%LOG%"
if not "%RC%"=="0" (call :show_tail "%CHECK_OUT%" & call :error "The audio listener failed its self-test." & exit /b 1)
set "TRAINED="
set "MICS="
for /f "tokens=2,3" %%A in ('findstr.exe /B /C:"SBCHECK " "%CHECK_OUT%"') do (set "TRAINED=%%A" & set "MICS=%%B")
if "%TRAINED%"=="1" (call :ok "Listener packages load, trained sound classifier loaded") else (call :warn "Trained sound classifier could not be loaded - a placeholder model will be used. Run python_listener\train_classifier.py to fix.")
if "%MICS%"=="0" (call :warn "No microphone found. Connect one before using SoundBridge AI.") else (call :ok "%MICS% microphone input device(s) found")
exit /b 0

rem --- App for Edge ----------------------------------------------------------
rem Optional: problems here are warnings, they never stop the API or listener.
:setup_app
if not "%OPEN_APP_IN_EDGE%"=="1" (call :ok "Skipped - OPEN_APP_IN_EDGE=0 in soundbridge.config" & exit /b 0)
call :app_prereqs || exit /b 0
call :ok "Flutter SDK - %FLUTTER_BAT%"
echo        ..    Fetching the app's Flutter packages
>> "%LOG%" echo === flutter pub get in %APP_DIR%
pushd "%APP_DIR%"
call "%FLUTTER_BAT%" pub get >> "%LOG%" 2>&1
set "RC=%errorlevel%"
popd
if not "%RC%"=="0" (call :show_tail "%LOG%" & call :warn "flutter pub get failed, so the app may not open in Edge. The API server and listener are not affected." & exit /b 0)
call :ok "App packages ready"
exit /b 0

:app_prereqs
rem Sets FLUTTER_BAT. Exit 1, after a warning, when the app cannot be started.
if not exist "%APP_DIR%\pubspec.yaml" (call :warn "flutter_app folder not found, so the app will not open in Edge." & exit /b 1)
call :find_flutter
if not defined FLUTTER_BAT goto :app_no_flutter
call :find_edge
if not defined EDGE_EXE (call :warn "Microsoft Edge not found, so the app will not open in Edge." & exit /b 1)
exit /b 0
:app_no_flutter
call :warn "Flutter SDK not found, so the app will not open in Edge."
echo              Install it from https://docs.flutter.dev/get-started/install and add
echo              its bin folder to PATH, or set OPEN_APP_IN_EDGE=0 in soundbridge.config.
exit /b 1

:find_flutter
set "FLUTTER_BAT="
for /f "delims=" %%F in ('where.exe flutter.bat 2^>nul') do if not defined FLUTTER_BAT set "FLUTTER_BAT=%%F"
if defined FLUTTER_BAT exit /b 0
for %%D in ("%FLUTTER_ROOT%" "%SystemDrive%\flutter" "%USERPROFILE%\flutter" "%USERPROFILE%\dev\flutter" "%USERPROFILE%\development\flutter" "%LOCALAPPDATA%\flutter") do if not defined FLUTTER_BAT if exist "%%~D\bin\flutter.bat" set "FLUTTER_BAT=%%~D\bin\flutter.bat"
exit /b 0

:find_edge
set "EDGE_EXE="
if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" set "EDGE_EXE=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if not defined EDGE_EXE if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" set "EDGE_EXE=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
exit /b 0

rem --- Speech model ----------------------------------------------------------
:ensure_model
call :model_present
if not errorlevel 1 (call :ok "Speech model %MODEL_NAME% found" & exit /b 0)
call :warn "Speech model not found: %MODEL_DIR%"
if not exist "%SystemRoot%\System32\curl.exe" goto :model_manual
if not exist "%SystemRoot%\System32\tar.exe" goto :model_manual
if exist "%MODEL_ZIP%" "%SystemRoot%\System32\tar.exe" -tf "%MODEL_ZIP%" >nul 2>&1 && goto :model_extract
choice.exe /C YN /M "             Download it now? It is about 1.9 GB"
if errorlevel 2 goto :model_manual
echo        ..    Downloading %MODEL_URL%
"%SystemRoot%\System32\curl.exe" -L --fail --retry 3 --retry-delay 5 -C - -o "%MODEL_ZIP%" "%MODEL_URL%"
if errorlevel 1 goto :model_download_failed

:model_extract
echo        ..    Extracting %MODEL_NAME%.zip - this takes a few minutes
"%SystemRoot%\System32\tar.exe" -xf "%MODEL_ZIP%" -C "%ROOT_NOSLASH%"
if errorlevel 1 (call :error "Could not extract %MODEL_ZIP%. Delete it and run start.bat again." & exit /b 1)
call :model_present
if errorlevel 1 (call :error "The download finished but no model files were found in %MODEL_DIR%." & exit /b 1)
del /q "%MODEL_ZIP%" >nul 2>&1
call :ok "Speech model installed"
exit /b 0

:model_download_failed
call :error "Downloading the speech model failed."
echo    Check the internet connection and run start.bat again - the download resumes.
echo    If it keeps failing, delete %MODEL_ZIP% and try again.
exit /b 1

:model_manual
call :error "The Vosk speech model is required."
echo    Download %MODEL_URL%
echo    and extract it so this folder exists: %MODEL_DIR%
exit /b 1

:model_present
rem Same markers audio_listener.py looks for, directly inside or one folder down.
for %%M in (am conf graph) do if exist "%MODEL_DIR%\%%M\" exit /b 0
if not exist "%MODEL_DIR%\" exit /b 1
for /d %%D in ("%MODEL_DIR%\*") do for %%M in (am conf graph) do if exist "%%~D\%%M\" exit /b 0
exit /b 1

rem ===========================================================================
rem  Launch helpers
rem ===========================================================================
:stop_services
rem Kills the cmd windows whose command line names this start.bat plus the
rem service marker, together with their Python child processes. The marker is
rem split in two so this helper's own command line never matches it.
set "STOPPED=0"
for /f "usebackq delims=" %%N in (`call "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "$m = '__soundbridge' + '_service'; $b = $env:SB_SELF; $n = 0; Get-CimInstance Win32_Process -Filter 'Name=''cmd.exe''' | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($m) -and $_.CommandLine.IndexOf($b, [StringComparison]::OrdinalIgnoreCase) -ge 0 } | ForEach-Object { taskkill.exe /PID $_.ProcessId /T /F *> $null; $n++ }; $n" 2^>nul`) do set "STOPPED=%%N"
exit /b 0

:check_port
rem Retries for a few seconds: a just-stopped server can hold the port briefly.
set /a _TRIES=0
:check_port_loop
"%API_PY%" -c "import socket; s = socket.socket(); s.bind(('0.0.0.0', %API_PORT%)); s.close()" >nul 2>&1
if not errorlevel 1 (call :ok "Port %API_PORT% is free" & exit /b 0)
set /a _TRIES+=1
if %_TRIES% LSS 5 (call :sleep1 & goto :check_port_loop)
set "PORT_PID="
for /f "tokens=2,3,5" %%A in ('netstat.exe -ano -p TCP') do (
    set "_ADDR=%%A"
    if "%%B"=="0.0.0.0:0" if "!_ADDR:*:=!"=="%API_PORT%" set "PORT_PID=%%C"
)
if not defined PORT_PID goto :check_port_reserved
set "PORT_PROC=another program"
for /f "tokens=1 delims=," %%N in ('tasklist.exe /FI "PID eq %PORT_PID%" /FO CSV /NH 2^>nul') do set "PORT_PROC=%%~N"
call :error "Port %API_PORT% is already in use by %PORT_PROC%, PID %PORT_PID%."
echo    If that is an API server you started by hand, close it first.
echo    Otherwise choose another port: change API_PORT in soundbridge.config
echo    and enter the same port in the phone app.
exit /b 1
:check_port_reserved
call :error "Port %API_PORT% cannot be opened. Windows may have reserved it, for example for Hyper-V or WSL."
echo    Choose another port: change API_PORT in soundbridge.config
echo    and enter the same port in the phone app.
exit /b 1

:ensure_firewall
if not "%CONFIGURE_FIREWALL%"=="1" exit /b 0
set "FW_RULE=SoundBridge-AI-API-%API_PORT%"
set "FW_ARGS=advfirewall firewall add rule name=%FW_RULE% dir=in action=allow protocol=TCP localport=%API_PORT% remoteip=localsubnet profile=any"
set "SB_FW_ARGS=%FW_ARGS%"
netsh.exe advfirewall firewall show rule name="%FW_RULE%" >nul 2>&1
if not errorlevel 1 (call :ok "Firewall lets devices on the local network reach port %API_PORT%" & exit /b 0)
echo        ..    Adding a Windows Firewall rule so phones on your WiFi can reach port %API_PORT%
net.exe session >nul 2>&1
if not errorlevel 1 (
    netsh.exe %FW_ARGS% >nul 2>&1
) else (
    echo              Windows will ask for administrator permission.
    "%PS%" -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process -FilePath netsh.exe -ArgumentList $env:SB_FW_ARGS -Verb RunAs -WindowStyle Hidden -Wait -PassThru; exit $p.ExitCode } catch { exit 1223 }" >nul 2>&1
)
netsh.exe advfirewall firewall show rule name="%FW_RULE%" >nul 2>&1
if not errorlevel 1 (call :ok "Firewall rule %FW_RULE% added" & exit /b 0)
call :warn "Could not add the firewall rule, so phones may not be able to connect."
echo              Run start.bat again to retry, or set CONFIGURE_FIREWALL=0 in
echo              soundbridge.config to stop asking. To add it by hand, run this
echo              in an administrator Command Prompt:
echo                netsh %FW_ARGS%
exit /b 0

:wait_api
rem One Python process with a real deadline, polling once a second.
rem Exit 0 = port answers, 1 = timed out, 2 = the API window reported a crash.
"%API_PY%" -c "import os, socket, sys, time; d = time.time() + %API_START_TIMEOUT%; f = os.environ.get('SB_API_EXIT', ''); sys.exit(next(r for r in (0 if socket.socket().connect_ex(('127.0.0.1', %API_PORT%)) == 0 else 2 if os.path.exists(f) else (time.sleep(1) or (1 if time.time() >= d else None)) for _ in iter(int, 1)) if r is not None))" >nul 2>&1
exit /b %errorlevel%

:wait_listener
rem Same idea as :wait_api. Exit 0 = ready file written, 1 = timed out,
rem 2 = the listener window reported a crash.
"%API_PY%" -c "import os, sys, time; d = time.time() + %LISTENER_START_TIMEOUT%; r = os.environ.get('SB_LISTENER_READY_FILE', ''); f = os.environ.get('SB_LISTENER_EXIT', ''); sys.exit(next(c for c in (0 if os.path.exists(r) else 2 if os.path.exists(f) else (time.sleep(1) or (1 if time.time() >= d else None)) for _ in iter(int, 1)) if c is not None))" >nul 2>&1
exit /b %errorlevel%

:start_app
rem Opens the app in Edge through "flutter run", pointed at 127.0.0.1 so it
rem never depends on the LAN address. APP_STATUS feeds the summary.
set "APP_STATUS=off"
if not "%OPEN_APP_IN_EDGE%"=="1" exit /b 0
set "APP_STATUS=failed"
call :app_prereqs || exit /b 0
rem A fixed port keeps the same browser origin, so the app's saved settings
rem survive restarts. A just-closed app can hold the port for a moment.
set "SB_WEB_PORT=%APP_WEB_PORT%"
set /a _TRIES=0
:start_app_port
"%API_PY%" -c "import socket; s = socket.socket(); s.bind(('127.0.0.1', %APP_WEB_PORT%)); s.close()" >nul 2>&1
if not errorlevel 1 goto :start_app_go
set /a _TRIES+=1
if %_TRIES% LSS 3 (call :sleep1 & goto :start_app_port)
call :warn "Port %APP_WEB_PORT% is in use - the app uses a random port this time, so its settings start fresh."
set "SB_WEB_PORT="
:start_app_go
set "SB_FLUTTER=%FLUTTER_BAT%"
start "SoundBridge AI - App in Edge" cmd.exe /c ""%SELF%" __soundbridge_service app"
call :ok "App is building - Edge opens with it in a minute or two"
set "APP_STATUS=started"
exit /b 0

:sleep1
rem ping-based delays are unreliable - on some PCs ping 127.0.0.1 takes ~9 s.
"%API_PY%" -c "import time; time.sleep(1)" >nul 2>&1
exit /b 0

:find_lan_ip
rem Address of the interface that holds the default route. Connecting a UDP
rem socket sends no packets.
set "LAN_IP="
for /f "usebackq delims=" %%I in (`call "%API_PY%" -c "import socket; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.connect(('10.255.255.255', 1)); print(s.getsockname()[0])" 2^>nul`) do set "LAN_IP=%%I"
if defined LAN_IP if "!LAN_IP:~0,4!"=="127." set "LAN_IP="
exit /b 0

:summary
echo.
echo  ==========================================================
echo    SoundBridge AI is running
echo  ==========================================================
echo    API server   http://127.0.0.1:%API_PORT%/api/status
if "%LST_STATUS%"=="started" echo    Listener     listening - speech model loaded
if "%LST_STATUS%"=="slow" echo    Listener     still loading the speech model - watch its window
if "%LST_STATUS%"=="failed" echo    Listener     NOT running - see the warning above
if "%APP_STATUS%"=="started" echo    App in Edge  opens when its build finishes and connects to 127.0.0.1:%API_PORT%
if "%APP_STATUS%"=="started" echo                 by itself - no address to enter. Close Edge to quit it.
if "%APP_STATUS%"=="failed" echo    App in Edge  not started - see the warning above
if "%APP_STATUS%"=="off" echo    App in Edge  off - set OPEN_APP_IN_EDGE=1 in soundbridge.config to enable
echo.
if not defined LAN_IP goto :summary_noip
echo    Phone app    Connection Settings -^> Host %LAN_IP%   Port %API_PORT%
echo                 To test, open this in the phone's browser:
echo                 http://%LAN_IP%:%API_PORT%/api/status
goto :summary_rest
:summary_noip
echo    Phone app    Could not detect this PC's network address. Run ipconfig and
echo                 enter the IPv4 address of the WiFi adapter, port %API_PORT%.
:summary_rest
echo.
echo    Settings     %CONFIG%
echo    API log      %API_DIR%\api_server.log
echo  ==========================================================
exit /b 0

rem ===========================================================================
rem  Output helpers
rem ===========================================================================
:ok
echo        OK    %~1
exit /b 0

:warn
echo        WARN  %~1
exit /b 0

:error
echo.
echo  [ERROR] %~1
exit /b 1

:show_tail
set "SB_TAIL=%~1"
echo.
echo    ---- last lines of %~1 ----
"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath $env:SB_TAIL -Tail 20" 2>nul
echo    ------------------------------------------------------------
exit /b 0
