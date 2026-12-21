import Flutter
import UIKit

public class OfferBuzzerPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "in.easycloud.sheetal_partner/offer_buzzer",
      binaryMessenger: registrar.messenger()
    )
    let instance = OfferBuzzerPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start", "stop":
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
