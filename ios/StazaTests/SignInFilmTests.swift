import Metal
import simd
import UIKit
import XCTest
@testable import Staza

/// Makes the film behind the sign-in screen with the light ride itself. Not part of the normal suite. To make it again:
///
///     cd ios && TEST_RUNNER_SIGN_IN_FILM=/tmp/film xcodebuild test -project Staza.xcodeproj -scheme Staza \
///       -destination 'platform=iOS Simulator,name=<iPhone>' -only-testing:StazaTests/SignInFilmTests
///     ffmpeg -framerate 60 -i /tmp/film/%03d.png -c:v hevc_videotoolbox -b:v 5M -tag:v hvc1 -pix_fmt yuv420p -color_primaries bt709 \
///       -color_trc bt709 -colorspace bt709 -movflags +faststart Staza/Resources/SignIn.mp4
///
/// The last picture goes into the asset `SignIn`.
final class SignInFilmTests: XCTestCase {
    /// Nobody's ride: an invented one along public streets in the middle of Berlin, in the shape of the S.
    private static let route = #"{mr_I}y}pAEJEBE?B\@NT~DPrCZtFF~@BHBFSDB^B`@@LBj@?NEl@AJAF?FIh@CTAHEXIn@Mz@MtACl@c@fDGb@?X?PBh@JfD?TL~D@Z@JHrCBx@B`A?h@?B?D?\RNCJ?@ABA@CF?BA@ABCFEJEN~AtAl@f@t@l@\\@PJJHHFFFF@@@B@@@@@@HHLNJLHHg@r@KTMRUh@Ob@K`@UlAwAvHMr@ADCJENADAHWrAALC\ADCXO|AA@KDEb@G`@CLEb@Gb@ALCLGf@AJk@fFKlACX_@tDGl@WfC?FAHAF?HCTE\[zCMnACXEt@AT?L?b@@Z?L@NDrBBlABr@@f@OV?BEFEJHd@BP@JDPFNDnBBfA@V@j@?F@LBtA@l@B|@FdC?L@\Hn@@JBLN`AZnBLz@Jv@f@xCF^Ff@Jj@PjAFb@FZBP@LJx@BN@DNnA@JFf@@D@L@L@@@LR~ALdA`@~C@LF^D\PpA@N@JT`BFf@D\Fd@D\Fh@BRZlC@JD\@T@F@RVMhBOVANCD?n@G`@Ex@I^CHAp@IPAXCXC@Aj@G^E|@GFA\E^E|@K~@Id@MJEn@KJALC??PCvAM@?RCHAh@GFA`BOHAFAl@ETCDAFAPA@?BDBDNApAM@?J@L@@?B@?@?B?DdCQn@GF@@?JEHCDCBE?G?CAOJARC`AKB?JALA?P@F@?~AO^EHAB??GASRCZC\ERCD?BAD?~AMVCbAIB?NCLAD?FANHB?VCXCPO`@C@AD?PCRCB?@?XCPCLMNA?GAEr@IH?DAHAH?BApCUDAHAH?@Az@I\Ep@EFGB?B?BAB?@?D?@AD?DAXCNDd@EBAZCZED?HAH?BAB?l@GpAMDA?C?KB?@ALALADAEkBF?NCPCRA@j@Bd@?\@F?B}@HAOEkBMoEDAAG?OAO?IEIGaBG}BCgAEaAAq@U{JAk@Ao@UyG?CAW?KAUA[CiAEkBG{BE{BEkAGe@MBODEc@E]ESAEIa@GWHIBO@AFIFIDGBCDEFAPS\e@TWz@iATWFI@CHIfB{BX_@FGX_@BCDGl@u@LQDEJMHM\a@DE`AmAHIDCDEBCd@q@^i@BEHELQBMDGp@cAHCLQDM@ERWFKFCT[BMBCV]DCJMDGFONUv@mAAGAC?EBCDGFG@CHKDIPUBEf@u@FIT[@BBH@D?@zCkEZa@D?p@\?GBM@K@C`@TF}@p@a@@BHF@MBC@GCMEUXODWZRNJGXHh@JEFE@?FDNJBK@E@G@E@E@G@KIEEWGa@E_@Ii@?A@MVuAD[DWBIHOJM@AJQHMPU@CFKf@s@T_@z@qA@CBALSNUj@}@\i@l@_AHO@EFUD@PJn@`@bBfAHFPJFa@@AFY@KBKH]DQ@Kj@sCHa@Nq@PaA@CLo@Hi@DUHa@@ENu@PaABK@A@GBBDFLLDC?AHCFEXQAI?A?KAQ?CIDAI?EHMCM?C?C?GAO?CM@?B?N?DF??B?L@B?H?DG?F??E?IAC?M?CG??E?O?CLA?B@N?F?B?BBLIL?D@HHE?B@P?J?@@HB?D@H?B?H@@IDWAo@@Ol@WPITKnAk@z@a@hBy@z@c@r@g@DCJIHIBCFIJQz@e@BATOLGBCJIFGLMHG|BoABA\Qn@]h@Yf@YlAq@dAk@BA^SHEHEDCBAXOBCb@UfAi@n@]PKfAk@JG@?JGDA@AHELIt@a@fAm@JEHEDCDCHEHG`B}@JEDElBeAh@WtCyAP?B???NEJAHCJCLA@AB?DODB@E@ABQBKBMNLNCj@b@?Tv@l@r@h@LD\JEP?FCLEN?@ADENABCJOv@YtAHDBBHFEPMp@CLCLGVOj@GXYtAIf@CHAJAFAFALEd@CZAXA`@I`AKdBEf@AR?DALE`@Cd@GdAE^q@fKOrB?HIdAKtAKzA?FEd@AREh@ATAL?FGv@Cb@MbBMhBEt@IbAIpAAFKbBAJIhAEf@Ep@GfAEj@KCCAEAMfBEv@G\APEXI`@IEAFCJCL?BECC@SOG\RNI`@Mr@Ib@AP?d@EhACn@A~@?F?F?L?J?N?J?J?N?HIz@MbAEd@K~@Ed@a@bDG`@Gj@EVE`@K`AIl@Ir@SxAYzBCLCTCPAF{A`MCR?DAHAJu@hGAHAJAJAFcApIAF?FCNCR?BAFw@~GAJAFAJAJcAbIALAFALALOpAQxAMjAy@xGCN??CRALCNALGCMIICCC[QWO"#
    private static let framing = TrailFraming(aspect: 0.8, box: CGRect(x: 0.12, y: 0.16, width: 0.76, height: 0.56))

    func testMakeFilm() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SIGN_IN_FILM"] else { throw XCTSkip("Only by hand") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let route = try XCTUnwrap(LightRideRoute(coordinates: LitWorldResponse.decode(Self.route))), field = LightField(route: route)
        let camera = TrailCamera(line: route.line, framing: Self.framing), timeline = LightRideTimeline(route: route)
        let template = try await LightRideTiles.template(styleURL: XCTUnwrap(URL(string: "https://tiles.openfreemap.org/styles/liberty")), session: .shared)
        let tiles = LightRideTileCache(template: template, session: .shared)
        let plan = LightRideTilePlan(endOf: timeline, camera: camera)
        let stream = LightRideStream(device: device, plan: plan, route: route, field: field, gates: []) { await tiles.data($0) }
        await stream.waitUntilReady(time: 0)
        let isComplete = await tiles.isComplete
        XCTAssertTrue(plan.isCompact && isComplete)
        let renderer = try LightRideRenderer(device: device, timeline: timeline, field: field, stream: stream)

        let width = 1_080, height = 1_350, seconds = 3.2, count = Int(seconds * 60)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRideRenderer.outputFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let output = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        for index in 0..<count {
            let time = Double(index) / 60, share = min(1, time / 2.6)
            // Starts moving at once and arrives gently; the light behind it catches up a little longer.
            let ridden = route.length * Float(sin(share * .pi / 2) * 0.5 + LightRideTimeline.smootherstep(share) * 0.5)
            let after = Float(LightRideTimeline.smootherstep((time - 2.1) / 1.1))
            var frame = timeline.frame(at: timeline.duration, aspect: Self.framing.aspect)
            (frame.eye, frame.target) = (camera.eye, camera.target)
            frame.ridden = ridden + after * 700
            frame.rider = LightRideRoute.position(on: route.line, at: min(ridden, route.length), within: route.stretch(at: min(ridden, route.length)))
            frame.pace = 6 - 5 * after
            frame.fade = Float(LightRideTimeline.smootherstep(time / 0.3))
            let commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            renderer.encode(frame, time: time, into: output, commands: commands)
            commands.commit()
            await commands.completed()
            let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                  space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: info))
            output.getBytes(try XCTUnwrap(context.data), bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let image = UIImage(cgImage: try XCTUnwrap(context.makeImage()))
            try image.pngData()?.write(to: URL(filePath: folder).appending(path: String(format: "%03d.png", index)))
        }
    }
}
