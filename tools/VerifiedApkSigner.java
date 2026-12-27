import com.android.apksig.ApkVerifier;
import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import java.util.Locale;

/** Verify Android SDK signatures and export public, canonical digests only.
 * apksigner --verbose is a human report, not a stable wire format. */
final class VerifiedApkSigner {
    public static void main(String[] args) throws Exception {
        if (args.length != 2) throw new IllegalArgumentException("Expected APK and exported DER");
        var result = new ApkVerifier.Builder(new File(args[0])).build().verify();
        if (!result.isVerified() || !result.isVerifiedUsingV2Scheme()
                || !result.isVerifiedUsingV3Scheme() || result.getSignerCertificates().size() != 1) {
            throw new SecurityException("Need one verified v2 and v3 APK signer");
        }
        X509Certificate signer = result.getSignerCertificates().get(0);
        if (signer.getSubjectX500Principal().getName().toLowerCase(Locale.ROOT).contains("android debug")) {
            throw new SecurityException("Debug signing is forbidden");
        }
        byte[] der = signer.getEncoded();
        if (!MessageDigest.isEqual(der, Files.readAllBytes(Path.of(args[1])))) {
            throw new SecurityException("APK signer differs from the verified release certificate");
        }
        for (String algorithm : new String[] {"SHA-256", "SHA-1"}) {
            var hex = HexFormat.of().formatHex(MessageDigest.getInstance(algorithm).digest(der));
            System.out.println("Signer #1 certificate " + algorithm + " digest: " + hex);
        }
    }
}
