// From Strata 5.0.3 (AGPL-3.0, https://github.com/huzaifahshahid71-ops/Strata), trimmed for Omni.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Omni's own refresh, without SideStore: re-sign a copy of Omni with fresh profiles, then install it as an
/// upgrade through the remote-pairing tunnel (WireGuard or LocalDevVPN) using AFC and installation_proxy from idevice.
@interface StrataSelfRefresh : NSObject
/// Bundle identifiers of Omni and each extension, keyed by the bundle's path relative to Omni.app ("" = Omni).
+ (NSDictionary<NSString *, NSString *> *)bundleIdentifiersInApp:(NSURL *)app;
/// Entitlements in the signatures of Omni and each extension, keyed like bundleIdentifiersInApp:.
+ (NSDictionary<NSString *, NSDictionary *> *)installedEntitlementsInApp:(NSURL *)app;
/// Whether the bundle at `relative` carries one of these certificates (DER) in its code signature.
+ (BOOL)bundle:(NSString *)relative inApp:(NSURL *)app isSignedWithAnyOf:(NSArray<NSData *> *)certificates;
/// Copies Omni.app into `directory`/Payload/ and returns the copy.
+ (nullable NSURL *)copyInstalledAppTo:(NSURL *)directory error:(NSError **)error;
/// Signs every framework and dylib, then each extension and Omni itself with the profile for its bundle path.
/// Each bundle gets the entitlements in `entitlements` (by bundle path), or keeps the ones it is signed with now
/// when that is nil; the profile supplies the rest. Fails unless the result can replace the installed Omni.
+ (BOOL)signApp:(NSURL *)app p12:(NSData *)p12 password:(NSString *)password profiles:(NSDictionary<NSString *, NSData *> *)profiles
   entitlements:(nullable NSDictionary<NSString *, NSDictionary *> *)entitlements work:(NSURL *)work error:(NSError **)error;
/// Gives a newer Omni the identity of the installed one: bundle IDs, shared group and installer certificate.
/// Returns the entitlements each of its bundles has to be signed with.
+ (nullable NSDictionary<NSString *, NSDictionary *> *)adoptInstalledIdentityInApp:(NSURL *)app error:(NSError **)error;
/// Signs any other app, with one profile for the app and its extensions. Its permissions are the profile's.
+ (BOOL)signOtherApp:(NSURL *)app p12:(NSData *)p12 password:(NSString *)password profile:(NSData *)profile
applicationIdentifier:(NSString *)applicationIdentifier work:(NSURL *)work error:(NSError **)error;
/// Zips `directory` (holding Payload/) into an .ipa.
+ (nullable NSURL *)zipPayloadIn:(NSURL *)directory error:(NSError **)error;
/// Installs provisioning profiles on this iPhone (misagent) and reads them back. Nothing is signed or reinstalled:
/// Omni keeps running until the new profiles expire. Fails unless every profile is found on the device afterwards.
+ (BOOL)installProfiles:(NSArray<NSData *> *)profiles uuids:(NSArray<NSString *> *)uuids pairingFile:(NSString *)pairingPath
                address:(NSString *)address port:(uint16_t)port progress:(void (^)(double fraction, NSString *step))progress error:(NSError **)error;
/// This iPhone's identifier (UDID), which Apple needs to register it. Asks the iPhone itself through the VPN.
+ (nullable NSString *)deviceIdentifierWithPairingFile:(NSString *)pairingPath address:(NSString *)address port:(uint16_t)port error:(NSError **)error
    NS_SWIFT_NAME(deviceIdentifier(pairingFile:address:port:));
/// Uploads and installs the IPA. `replacingStrata`: as an upgrade of Omni, which closes when iOS replaces it.
+ (BOOL)installIPA:(NSURL *)ipa replacingStrata:(BOOL)replacingStrata pairingFile:(NSString *)pairingPath address:(NSString *)address port:(uint16_t)port
          progress:(void (^)(double fraction, NSString *step))progress error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
