#pragma once

#include <cstdio>

static bool PlayerHasDisplay() {
#ifdef _DEBUG
  if (GetEnvironmentVariableW(L"XINGYU_TEST_NO_DISPLAY", nullptr, 0)) {
    return false;
  }
#endif
  return true;
}

// A GUI runner may have no console. Keep diagnostics opt-in and debug only.
static void PlayerDiagnostic(const char* stage, HRESULT result) {
#ifdef _DEBUG
  wchar_t path[MAX_PATH];
  DWORD length = GetEnvironmentVariableW(L"XINGYU_PLAYER_LOG", path, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return;
  FILE* log = nullptr;
  if (_wfopen_s(&log, path, L"a") == 0) {
    std::fprintf(log, "%s HRESULT=0x%08lX\n", stage,
                 static_cast<unsigned long>(result));
    std::fclose(log);
  }
#endif
}
