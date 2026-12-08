@echo off
REM Compila o programa AG Vexa e coloca o AGVexa.exe na pasta do kit (junto dos scripts .ps1).
REM Precisa do .NET SDK (https://dotnet.microsoft.com/download) ou do Visual Studio Community
REM com a carga "Desenvolvimento para desktop com .NET".
cd /d "%~dp0"
where dotnet >nul 2>nul
if errorlevel 1 (
    echo O .NET SDK nao foi encontrado.
    echo Instale em https://dotnet.microsoft.com/download ou abra o AGVexa.csproj no Visual Studio.
    pause
    exit /b 1
)
dotnet build "AGVexa\AGVexa.csproj" -c Release -o "%~dp0saida"
if errorlevel 1 (
    echo.
    echo Falha ao compilar. Copie as mensagens de erro acima e mande para correcao.
    pause
    exit /b 1
)
copy /y "%~dp0saida\AGVexa.exe" "%~dp0..\AGVexa.exe" >nul
echo.
echo Pronto: AGVexa.exe copiado para a pasta do kit.
pause
