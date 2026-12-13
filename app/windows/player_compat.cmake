# video_player_win 3.3.2 requires a DXGI adapter with video support. Flutter
# may provide no adapter on virtual desktops. Keep the package cache intact
# and compile a private copy with a WARP fallback for those machines.
set(player_target video_player_win_plugin)
get_target_property(player_dir ${player_target} SOURCE_DIR)
get_target_property(player_sources ${player_target} SOURCES)
set(grabber "${player_dir}/my_grabber_player.cpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${grabber}")
file(READ "${grabber}" player_code)

function(replace_player_code before after)
  string(FIND "${player_code}" "${before}" offset)
  if(offset EQUAL -1)
    message(FATAL_ERROR "Review video_player_win compatibility after plugin update")
  endif()
  string(REPLACE "${before}" "${after}" result "${player_code}")
  set(player_code "${result}" PARENT_SCOPE)
endfunction()

replace_player_code("HRESULT MyPlayer::initD3D11()" [=[
#include "player_diagnostics.h"
HRESULT MyPlayer::initD3D11()]=])
replace_player_code("    CHECK_HR(hr);" [=[
    if (FAILED(hr)) {
        PlayerDiagnostic("Default D3D11 device failed, trying WARP", hr);
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
            &pDX11Device, nullptr, nullptr);
        PlayerDiagnostic("WARP device", hr);
    }
    CHECK_HR(hr);]=])
# A software device may have no attached display. Pace frames even when
# the original adapter is missing or its output disappears during playback.
replace_player_code("m_adapter->EnumOutputs(0, &pDXGIOutput);" [=[
    if (PlayerHasDisplay() && m_adapter.get() != nullptr) {
        HRESULT outputResult = m_adapter->EnumOutputs(0, &pDXGIOutput);
        if (FAILED(outputResult)) pDXGIOutput.reset();
    }]=])
replace_player_code("pDXGIOutput->WaitForVBlank();" [=[
        if (!pDXGIOutput || FAILED(pDXGIOutput->WaitForVBlank())) {
            Sleep(16);
        }]=])
replace_player_code("printErrorMessage(param1);" [=[
            PlayerDiagnostic("Media Engine error", static_cast<HRESULT>(param2));
            printErrorMessage(param1);]=])
replace_player_code("m_loadCallback(SUCCEEDED(hr));" [=[
        PlayerDiagnostic("OpenURL failed", hr);
        m_loadCallback(SUCCEEDED(hr));]=])
replace_player_code("m_loadCallback(true);" [=[
            PlayerDiagnostic("Media Engine can play", S_OK);
            m_loadCallback(true);]=])

set(local_grabber "${CMAKE_CURRENT_BINARY_DIR}/player_compat.cpp")
file(WRITE "${local_grabber}" "${player_code}")
list(REMOVE_ITEM player_sources my_grabber_player.cpp)
list(APPEND player_sources "${local_grabber}")
set_property(TARGET ${player_target} PROPERTY SOURCES "${player_sources}")
target_include_directories(${player_target} PRIVATE "${player_dir}" "${CMAKE_CURRENT_LIST_DIR}")
