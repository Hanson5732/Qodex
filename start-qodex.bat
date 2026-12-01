@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title Qodex 本地工作台

rem ---------------------------------------------------------------------------
rem Qodex 一键启动（Windows）：Docker 数据库 + 三个 Python 后端 + 网页前端
rem
rem   start-qodex.bat             启动全部服务，就绪后打印网页地址
rem   start-qodex.bat status      查看 8091/8092/8093/3000 与数据库容器状态
rem   start-qodex.bat stop        停止占用 3000/8091/8092/8093 的进程，数据库容器保留
rem   start-qodex.bat setup       首次安装依赖，成功后继续启动
rem   start-qodex.bat 3100        换网页端口，其余端口不变
rem
rem 脚本可以放在仓库根目录，也可以放在桌面或任意目录。它按以下顺序定位仓库：
rem   QODEX_ROOT 环境变量 -> 脚本旁边的 qodex-root.txt -> 脚本所在目录及其上两层
rem   -> 常见位置（桌面\Qodex、文档\Qodex、D:\Code\hku\LLM\Qodex 等）
rem   -> 都找不到时提示你把 Qodex 文件夹拖进窗口一次，并把路径写到
rem      qodex-root.txt，下次直接使用。
rem
rem 启动逻辑复用 scripts\start-local.ps1 与 scripts\local-stack.py；本脚本只做前置
rem 检查、仓库定位、数据库项目名对齐和本机环境兼容。运行期间保持窗口打开，Ctrl+C
rem 只停止本次启动的进程，数据库容器与数据卷保留。
rem
rem 两点需要注意：
rem
rem 1. 数据库项目名。本机既有 PostgreSQL 数据卷是
rem    qodex-exam-checker_exam_checker_postgres_data，而 compose.yaml 声明
rem    name: qodex-minimal-20261125。按新名字启动会新建一个空数据卷，已有题库
rem    数据将不可见。脚本发现旧数据卷时用 COMPOSE_PROJECT_NAME 固定旧项目名；
rem    确实想换成新项目名时先设置 QODEX_COMPOSE_PROJECT=qodex-minimal-20261125。
rem
rem 2. 工作区进程与 Docker。若当前工作区目录带有 Low 完整性标签（DSH 等桌面工
rem    具的沙箱会留下这种常驻标签），工作区内的 exe 会以 Low 完整性启动，而
rem    Docker Desktop 的命名管道拒绝 Low 完整性访问。此时 local-stack.py 里的
rem    docker compose 会报 permission denied。脚本会检测这种情况，改由本脚本
rem    在 cmd 侧完成数据库准备，再让 local-stack.py 跳过数据库步骤启动服务。
rem    修复工作区完整性标签后，脚本会自动回到项目原有流程。
rem ---------------------------------------------------------------------------

set "SELF_DIR=%~dp0"
if "%SELF_DIR:~-1%"=="\" set "SELF_DIR=%SELF_DIR:~0,-1%"
set "CONF_FILE=%SELF_DIR%\qodex-root.txt"
set "PS=powershell -NoProfile -ExecutionPolicy Bypass"
set "WEB_PORT=3000"
set "MODE=%~1"
set "PYEXE=%~2"
if not defined PYEXE set "PYEXE=python"

if /i "%MODE%"=="help" goto :help
if /i "%MODE%"=="status" goto :status
if /i "%MODE%"=="stop" goto :stop
if /i "%MODE%"=="path" goto :show_path
echo %MODE%| findstr /r "^[1-9][0-9]*$" >nul 2>&1 && (set "WEB_PORT=%MODE%" & set "MODE=")

call :resolve_root
if not defined ROOT goto :no_root
set "COMPOSE_FILE=%ROOT%\pi-coding-agent\services\exam-checker\compose.yaml"
if /i "%MODE%"=="setup" goto :setup

:main
if not exist "%ROOT%\package.json" goto :no_root
if not exist "%COMPOSE_FILE%" goto :no_root
call :check_deps
if defined MISSING goto :fail_deps
if not exist "%ROOT%\.env.local" echo [提示] 未找到 .env.local：题库、组卷与历史仍可用；Pi 对话和 AI 审校需要先运行 scripts\configure-local.ps1 填写 Key。
call :ensure_docker
if errorlevel 1 exit /b 1
call :probe_running
if "%RUNNING%"=="1" goto :already_running
call :pin_compose_project
call :detect_python_docker

set "STACK_ARGS=-WebPort %WEB_PORT%"
if "%PYDOCKER%"=="0" (
    echo.
    echo [注意] 工作区内的 python 无法访问 Docker，这是工作区 Low 完整性标签导致的。
    echo        改由本脚本在 cmd 侧准备数据库，服务仍由项目脚本启动。
    call :prepare_database
    if errorlevel 1 goto :fail_db
    set "STACK_ARGS=%STACK_ARGS% -SkipDatabase"
)

echo.
echo [启动] 数据库 - 8091 审校 / 8092 组卷 / 8093 命题 - 网页 http://127.0.0.1:%WEB_PORT%
echo        日志目录 %ROOT%\.local\web-stack
echo        网页就绪后打开 http://127.0.0.1:%WEB_PORT% ；Ctrl+C 只停止本次启动的进程。
echo.
%PS% -File "%ROOT%\scripts\start-local.ps1" %STACK_ARGS%
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail_stack
echo.
echo [完成] 本次启动的服务已停止。数据库容器与数据卷保留，可再次运行本脚本。
exit /b 0

:already_running
echo [就绪] 服务已在运行，打开网页。
start "" "http://127.0.0.1:%WEB_PORT%"
exit /b 0

rem ---------------------------------------------------------------------------

:resolve_root
set "ROOT="
if defined QODEX_ROOT if exist "%QODEX_ROOT%\package.json" set "ROOT=%QODEX_ROOT%"
if defined ROOT exit /b 0
call :root_from_config
if defined ROOT exit /b 0
call :check_root_cand "%SELF_DIR%"
if defined ROOT exit /b 0
for %%p in ("%SELF_DIR%\..") do call :check_root_cand "%%~fp"
if defined ROOT exit /b 0
for %%p in ("%SELF_DIR%\..\..") do call :check_root_cand "%%~fp"
if defined ROOT exit /b 0
for %%p in ("%SELF_DIR%\..\..\..") do call :check_root_cand "%%~fp"
if defined ROOT exit /b 0
for %%c in (
    "%SELF_DIR%\Qodex"
    "%USERPROFILE%\Desktop\Qodex"
    "%USERPROFILE%\Documents\Qodex"
    "%USERPROFILE%\source\repos\Qodex"
    "%USERPROFILE%\Code\Qodex"
    "D:\Code\hku\LLM\Qodex"
    "C:\Code\hku\LLM\Qodex"
) do call :check_root_cand "%%~c"
if defined ROOT exit /b 0
call :root_ask
exit /b 0

:check_root_cand
if defined ROOT exit /b 0
if not exist "%~1\package.json" exit /b 0
if not exist "%~1\pi-coding-agent\services\exam-checker\compose.yaml" exit /b 0
set "ROOT=%~1"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
echo [定位] 自动找到仓库: %ROOT%
exit /b 0

:root_from_config
if not exist "%CONF_FILE%" exit /b 0
set "CFG="
for /f "usebackq delims=" %%r in ("%CONF_FILE%") do if not defined CFG set "CFG=%%~r"
if not defined CFG exit /b 0
if not exist "%CFG%\package.json" exit /b 0
if not exist "%CFG%\pi-coding-agent\services\exam-checker\compose.yaml" exit /b 0
set "ROOT=%CFG%"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
echo [定位] 使用记住的仓库: %ROOT%
exit /b 0

:root_ask
echo.
echo [定位] 没有自动找到 Qodex 仓库。请把 Qodex 文件夹（里面有 package.json）
echo        拖到本窗口，然后回车。只需要做一次，路径会记在 %CONF_FILE%
echo        也可以直接回车放弃，或把本脚本放回仓库根目录。
set "ANS="
set /p "ANS=仓库路径: "
if not defined ANS exit /b 0
set ANS=%ANS:"=%
if "%ANS:~-1%"=="\" set "ANS=%ANS:~0,-1%"
if not exist "%ANS%\package.json" (
    echo [错误] 该路径下没有 package.json: %ANS%
    exit /b 0
)
if not exist "%ANS%\pi-coding-agent\services\exam-checker\compose.yaml" (
    echo [错误] 该路径不是 Qodex 仓库，缺少 compose.yaml: %ANS%
    exit /b 0
)
set "ROOT=%ANS%"
echo %ANS%> "%CONF_FILE%"
echo [定位] 已记住仓库: %ROOT%
exit /b 0

:check_deps
where curl >nul 2>&1
if errorlevel 1 echo [提示] 未找到 curl，服务状态检查将不可用。
set "MISSING="
if not exist "%ROOT%\.venv\Scripts\python.exe" set "MISSING=%MISSING% .venv"
if not exist "%ROOT%\pi-coding-agent\node_modules" set "MISSING=%MISSING% pi-coding-agent\node_modules"
if not exist "%ROOT%\pi-coding-agent\apps\qodex-web\node_modules\next\dist\bin\next" set "MISSING=%MISSING% qodex-web\node_modules"
if not defined MISSING exit /b 0
echo [缺失] 首次运行需要安装依赖，未找到:%MISSING%
echo        执行: start-qodex.bat setup
exit /b 1

:ensure_docker
where docker >nul 2>&1
if errorlevel 1 (
    echo [缺失] 未找到 docker 命令，请先安装 Docker Desktop。
    exit /b 1
)
docker info >nul 2>&1
if not errorlevel 1 exit /b 0
echo [启动] Docker 引擎未就绪，正在打开 Docker Desktop 并等待。
call :launch_docker_desktop
set "TRIES=0"
:docker_wait
docker info >nul 2>&1
if not errorlevel 1 goto :docker_ok
set /a TRIES+=1
if %TRIES% GEQ 90 (
    echo [失败] Docker 在 180 秒内没有就绪，请手动启动 Docker Desktop 后重试。
    exit /b 1
)
timeout /t 2 >nul
goto :docker_wait
:docker_ok
echo [就绪] Docker 引擎已就绪。
exit /b 0

:launch_docker_desktop
set "DD="
for %%p in (
    "%LOCALAPPDATA%\Programs\DockerDesktop\Docker Desktop.exe"
    "%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
) do if exist "%%~p" if not defined DD set "DD=%%~p"
if not defined DD for /f "delims=" %%d in ('where docker 2^>nul') do if not defined DD call :derive_dd "%%d"
if defined DD (
    echo        启动: %DD%
    start "" "%DD%"
) else (
    echo        未找到 Docker Desktop 执行文件，请手动启动。
)
exit /b 0

:derive_dd
for %%i in ("%~dp1..\..") do set "DDROOT=%%~fi"
if exist "%DDROOT%\Docker Desktop.exe" set "DD=%DDROOT%\Docker Desktop.exe"
exit /b 0

:probe_running
set "RUNNING=1"
for %%p in (8091 8092 8093) do (
    curl -sf --max-time 2 -o nul "http://127.0.0.1:%%p/health" || set "RUNNING=0"
)
curl -sf --max-time 3 -o nul "http://127.0.0.1:%WEB_PORT%/" || set "RUNNING=0"
exit /b 0

:pin_compose_project
if defined QODEX_COMPOSE_PROJECT (
    set "COMPOSE_PROJECT_NAME=%QODEX_COMPOSE_PROJECT%"
    echo [配置] 使用指定的 compose 项目: %QODEX_COMPOSE_PROJECT%
    exit /b 0
)
docker volume inspect qodex-exam-checker_exam_checker_postgres_data >nul 2>&1
if errorlevel 1 exit /b 0
set "COMPOSE_PROJECT_NAME=qodex-exam-checker"
echo [配置] 发现既有数据卷，沿用 compose 项目 qodex-exam-checker 以保留题库数据。
exit /b 0

:detect_python_docker
set "PYDOCKER=0"
"%ROOT%\.venv\Scripts\python.exe" -c "import subprocess,sys;sys.exit(subprocess.run(['docker','info'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode)" >nul 2>&1
if not errorlevel 1 set "PYDOCKER=1"
exit /b 0

:load_db_env
set "PGUSER=qodex"
set "PGPASS=qodex-local"
set "PGDB=qodex"
set "PGPORT=5433"
set "PGURL="
if not exist "%ROOT%\.env.local" exit /b 0
for /f "usebackq eol=# tokens=1,* delims==" %%a in ("%ROOT%\.env.local") do (
    if /i "%%a"=="EXAM_CHECKER_POSTGRES_USER" set "PGUSER=%%~b"
    if /i "%%a"=="EXAM_CHECKER_POSTGRES_PASSWORD" set "PGPASS=%%~b"
    if /i "%%a"=="EXAM_CHECKER_POSTGRES_DB" set "PGDB=%%~b"
    if /i "%%a"=="EXAM_CHECKER_POSTGRES_PORT" set "PGPORT=%%~b"
    if /i "%%a"=="EXAM_CHECKER_DATABASE_URL" set "PGURL=%%~b"
)
if not defined PGURL set "PGURL=postgresql+asyncpg://%PGUSER%:%PGPASS%@127.0.0.1:%PGPORT%/%PGDB%"
exit /b 0

:prepare_database
call :load_db_env
echo [数据库] 启动 PostgreSQL 容器（项目 %COMPOSE_PROJECT_NAME%）。
docker compose -f "%COMPOSE_FILE%" up -d postgres
if errorlevel 1 (
    echo [失败] 无法启动 PostgreSQL 容器。
    exit /b 1
)
set "TRIES=0"
:db_wait
docker compose -f "%COMPOSE_FILE%" exec -T postgres pg_isready -U %PGUSER% -d %PGDB% >nul 2>&1
if not errorlevel 1 goto :db_ready
set /a TRIES+=1
if %TRIES% GEQ 60 (
    echo [失败] PostgreSQL 在 60 秒内没有就绪。
    exit /b 1
)
timeout /t 1 >nul
goto :db_wait
:db_ready
set "PYTHONPATH=%ROOT%;%ROOT%\pi-coding-agent\services\exam-checker\src;%ROOT%\pi-coding-agent\services\exam-assembly\src"
set "EXAM_CHECKER_DATABASE_URL=%PGURL%"
echo [数据库] 应用 Alembic 迁移。
pushd "%ROOT%\pi-coding-agent\services\exam-checker"
"%ROOT%\.venv\Scripts\python.exe" -m alembic upgrade head
set "RC=%ERRORLEVEL%"
popd
if not "%RC%"=="0" (
    echo [失败] Alembic 迁移失败，退出码 %RC%。
    exit /b 1
)
for %%f in ("%ROOT%\question_generation\sql\*.sql") do (
    echo [数据库] 应用 %%~nxf
    docker compose -f "%COMPOSE_FILE%" exec -T postgres psql -v ON_ERROR_STOP=1 -U %PGUSER% -d %PGDB% < "%%~ff"
    if errorlevel 1 (
        echo [失败] %%~nxf 应用失败。
        exit /b 1
    )
)
echo [数据库] 就绪。
exit /b 0

:setup
if not exist "%ROOT%\package.json" goto :no_root
echo [安装] 使用 Python: %PYEXE%
echo        安装 Python 与 Node 依赖，首次可能需要 5-15 分钟。
echo.
%PS% -File "%ROOT%\scripts\setup-local.ps1" -PythonPath "%PYEXE%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" goto :fail_setup
echo.
echo [安装] 依赖安装完成，开始启动。
echo.
goto :main

:show_path
call :resolve_root
if not defined ROOT goto :no_root
echo 仓库: %ROOT%
echo 网页: http://127.0.0.1:%WEB_PORT%
exit /b 0

:status
echo 后端与网页：
for %%p in (8091 8092 8093) do call :probe_one %%p /health
call :probe_one %WEB_PORT% /
echo 数据库：
docker ps --filter "label=com.docker.compose.service=postgres" --format "  {{.Names}}  {{.Status}}"
exit /b 0

:probe_one
curl -sf --max-time 3 -o nul "http://127.0.0.1:%~1%~2" >nul 2>&1
if errorlevel 1 (
    echo   [停止] http://127.0.0.1:%~1%~2
) else (
    echo   [就绪] http://127.0.0.1:%~1%~2
)
exit /b 0

:stop
echo [停止] 关闭占用 3000/8091/8092/8093 的进程。
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ports=@(3000,8091,8092,8093);$ids=Get-NetTCPConnection -State Listen -LocalPort $ports -ErrorAction SilentlyContinue|Select-Object -ExpandProperty OwningProcess -Unique;if(-not $ids){Write-Host '  没有进程监听这些端口。';exit 0};foreach($procId in $ids){$p=Get-Process -Id $procId -ErrorAction SilentlyContinue;if($p){Write-Host ('  停止 {0} {1}' -f $procId,$p.ProcessName);Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue}};Start-Sleep -Seconds 2;Write-Host '  完成。数据库容器保留。'"
exit /b 0

:help
echo 用法:
echo   start-qodex.bat            启动数据库、三个后端和网页
echo   start-qodex.bat status     查看各服务与数据库容器状态
echo   start-qodex.bat stop       停止占用 3000/8091/8092/8093 的进程
echo   start-qodex.bat setup      首次安装依赖后启动
echo   start-qodex.bat 3100       换网页端口
echo   start-qodex.bat path       显示脚本定位到的仓库路径
echo.
echo 脚本可放在任意目录。首次在别处运行会提示一次仓库路径，并记录到 qodex-root.txt。
exit /b 0

:no_root
echo.
echo [错误] 没有找到 Qodex 仓库（需要同时存在 package.json 和
echo        pi-coding-agent\services\exam-checker\compose.yaml）。
echo.
echo 解决方式任选其一:
echo   1. 重新运行，把 Qodex 文件夹拖进窗口后回车，路径会记住。
echo   2. 设置环境变量 QODEX_ROOT 指向仓库目录。
echo   3. 把本脚本放回仓库根目录再运行。
echo   4. 在脚本旁边创建 qodex-root.txt，写入仓库绝对路径。
pause
exit /b 1

:fail_deps
pause
exit /b 1

:fail_setup
echo [失败] 依赖安装失败，退出码 %RC%。
pause
exit /b %RC%

:fail_db
echo [失败] 数据库准备失败，Docker 容器与数据卷未删除。
pause
exit /b 1

:fail_stack
echo.
echo [失败] 启动失败，退出码 %RC%，日志在 %ROOT%\.local\web-stack
pause
exit /b %RC%
