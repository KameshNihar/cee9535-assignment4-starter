@echo off
cd /d "%~dp0"
Rscript A4_starter_script.R
if errorlevel 1 exit /b 1
