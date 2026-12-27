#pragma once

#include <windows.h>
#include <mfobjects.h>

#include <string>
#include <vector>

HRESULT CreatePlayerStream(const wchar_t* url,
                           const std::vector<std::wstring>& headers,
                           IMFByteStream** output);
