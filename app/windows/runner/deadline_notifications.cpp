#include "deadline_notifications.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shlobj.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.UI.Notifications.h>

#include <algorithm>
#include <chrono>

namespace {
using namespace winrt::Windows::UI::Notifications;
using winrt::Windows::Data::Xml::Dom::XmlDocument;
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;
constexpr wchar_t kAppId[] = L"cz.pinwork.Pinwork";

// The portable build registers the notification sender for the current user.
ToastNotifier Notifier() {
  static const auto notifier = [] {
    winrt::check_hresult(SetCurrentProcessExplicitAppUserModelID(kAppId));
    const auto key = std::wstring(L"Software\\Classes\\AppUserModelId\\") + kAppId;
    constexpr wchar_t name[] = L"Pinwork";
    winrt::check_win32(RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), L"DisplayName",
                                       REG_SZ, name, sizeof(name)));
    auto sender = ToastNotificationManager::CreateToastNotifier(kAppId);
    try {
      (void)sender.Setting();
    } catch (const winrt::hresult_error& e) {
      if (e.code() != HRESULT_FROM_WIN32(ERROR_NOT_FOUND)) throw;
      // Windows creates the scheduling endpoint on the sender's first Show.
      // Bootstrap it silently before querying permissions or the pending queue.
      XmlDocument xml;
      xml.LoadXml(L"<toast><visual><binding template='ToastGeneric'><text>Pinwork</text>"
                  L"</binding></visual><audio silent='true'/></toast>");
      ToastNotification first(xml);
      first.Tag(L"registration");
      first.Group(L"Pinwork");
      first.SuppressPopup(true);
      first.ExpirationTime(winrt::clock::now() + std::chrono::seconds(10));
      sender.Show(first);
      ToastNotificationManager::History().Remove(first.Tag(), first.Group(), kAppId);
    }
    return sender;
  }();
  return notifier;
}

std::string Id(const ScheduledToastNotification& item) {
  return winrt::to_string(item.Group()) + winrt::to_string(item.Tag());
}

void Put(const flutter::EncodableMap& args) {
  const auto id = std::get<std::string>(args.at(Value("id")));
  // A Windows toast group and tag can each hold 16 characters.
  const auto group = winrt::to_hstring(id.substr(0, 16));
  const auto tag = winrt::to_hstring(id.substr(16));
  XmlDocument xml;
  xml.LoadXml(L"<toast><visual><binding template='ToastGeneric'><text/><text/>"
              L"</binding></visual></toast>");
  auto nodes = xml.GetElementsByTagName(L"text");
  nodes.Item(0).InnerText(winrt::to_hstring(std::get<std::string>(args.at(Value("title")))));
  nodes.Item(1).InnerText(winrt::to_hstring(std::get<std::string>(args.at(Value("body")))));
  const auto ms = std::chrono::milliseconds(args.at(Value("at")).LongValue());
  const auto at = winrt::clock::from_sys(std::chrono::system_clock::time_point(ms));
  auto notifier = Notifier();
  if (at > winrt::clock::now()) {
    ScheduledToastNotification toast(xml, at);
    toast.Group(group);
    toast.Tag(tag);
    notifier.AddToSchedule(toast);
  } else {
    ToastNotification toast(xml);
    toast.Group(group);
    toast.Tag(tag);
    notifier.Show(toast);
  }
}
}  // namespace

void RegisterDeadlineNotifications(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<Value> channel(messenger, "cz.pinwork/deadlines",
                                         &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const auto& call, auto result) {
    try {
      if (call.method_name() == "authorize") {
        result->Success(Value(Notifier().Setting() == NotificationSetting::Enabled));
      } else if (call.method_name() == "pending") {
        List ids;
        for (const auto& item : Notifier().GetScheduledToastNotifications()) {
          ids.emplace_back(Id(item));
        }
        result->Success(Value(ids));
      } else if (call.method_name() == "cancel") {
        const auto& ids = std::get<List>(*call.arguments());
        auto notifier = Notifier();
        for (const auto& item : notifier.GetScheduledToastNotifications()) {
          if (std::find(ids.begin(), ids.end(), Value(Id(item))) != ids.end()) {
            notifier.RemoveFromSchedule(item);
          }
        }
        result->Success();
      } else if (call.method_name() == "put") {
        Put(std::get<flutter::EncodableMap>(*call.arguments()));
        result->Success();
      } else {
        result->NotImplemented();
      }
    } catch (const winrt::hresult_error& e) {
      result->Error("notifications", winrt::to_string(e.message()));
    } catch (const std::exception& e) {
      result->Error("notifications", e.what());
    }
  });
}
