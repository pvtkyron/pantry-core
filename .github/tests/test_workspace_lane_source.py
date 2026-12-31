"""Source Git fixtures: changed owners compile, independent owners reuse."""
import importlib.util,subprocess,tempfile,unittest
from pathlib import Path
P=Path(__file__).resolve().parents[1]/"scripts/workspace_lane_source.py";S=importlib.util.spec_from_file_location("p",P);M=importlib.util.module_from_spec(S);S.loader.exec_module(M)
GATE_SOURCES=('Launcher', 'VeraInternal/jni', 'etc/security/signing', 'etc/devtools/BuildWindowsLlvm.ps1', 'etc/devtools/BuildWindowsSlice.ps1', 'etc/devtools/RevEngineReleaseGate.py', 'etc/devtools/GenerateSignerPin.ps1', 'etc/devtools/RevEnginePackTool.cpp', 'etc/devtools/Add-CetCompatMetadata.ps1', 'etc/devtools/Build-RevEngineLauncher.ps1', 'REV-ENGINE.bat', 'etc/devtools/ValidatePantryContract.ps1', 'etc/devtools/ValidatePantryContract.impl.ps1', 'etc/devtools/ToolchainEnv.cmd', 'etc/publishing/Initialize-LocalPantrySigner.ps1', 'etc/publishing/Assert-FrozenBootstrap.ps1', 'etc/build/workspace-common.ps1', 'etc/build/toolchains.lock.json', '.gitattributes', 'VeraInternal/jni/Engine/External/overlay/overlay.cpp', 'VeraInternal/jni/Engine/External/overlay/overlay_imgui.hpp', 'VeraInternal/jni/Engine/External/core/ExternalScene.hpp', 'VeraInternal/jni/Engine/External/core/ExternalHostProcess.hpp', 'VeraInternal/jni/Engine/External/core/GuestAbi.hpp', 'VeraInternal/jni/Engine/Actors/ActorBoneContract.hpp', 'VeraInternal/jni/Engine/Actors/LiveBoneTraversal.hpp', 'VeraInternal/jni/Engine/Actors/VisibilityContract.hpp', 'VeraInternal/jni/Engine/Actors/PlayerProjectionContract.hpp', 'VeraInternal/jni/Engine/Actors/LobbyCharacterContract.hpp', 'VeraInternal/jni/Core/Runtime/UnreflectedOffsets32.hpp', 'VeraInternal/jni/SDK/Generated/REV-ENGINE_BuildABI.hpp', 'VeraInternal/jni/SDK/Generated/REV-ENGINE_RuntimeCoreLayout.inc.hpp', 'VeraInternal/jni/SDK/Generated/REV-ENGINE_RuntimeObjectArrays.inc.hpp', 'VeraInternal/jni/SDK/32/REV-ENGINE_NativeCoreABI.hpp', 'VeraInternal/jni/SDK/32/REV-ENGINE_Offsets.hpp', 'VeraInternal/jni/SDK/32/REV-ENGINE_SelectedValueTypes.hpp', 'VeraInternal/jni/SDK/64/REV-ENGINE_NativeCoreABI.hpp', 'VeraInternal/jni/SDK/64/REV-ENGINE_Offsets.hpp', 'VeraInternal/jni/SDK/64/REV-ENGINE_SelectedValueTypes.hpp')
class ScopeTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name)
        self.git("init","-q","-b","main");self.git("config","user.name","fixture");self.git("config","user.email","fixture@example.invalid")
        for p in ("etc/Distribution/game-scripts/a.lua","etc/Distribution/auth-service/worker.js","VeraInternal/jni/a.cpp","VeraInternal/a.cpp","Launcher/a.cpp","VeraInternal/jni/Services/Transport/pantry_contract.hpp","etc/security/signing/signer.json","etc/publishing/Compose-PantryDeliveryProvenance.ps1"):
            self.write(p,p)
        self.write("etc/devtools/RevEngineReleaseGate.py","SOURCES="+repr(GATE_SOURCES)+"\n")
        self.old=self.commit("original")
    def git(self,*a):return subprocess.check_output(["git","-C",str(self.root),*a],stderr=subprocess.DEVNULL).decode().strip()
    def write(self,p,s):
        f=self.root/p;f.parent.mkdir(parents=True,exist_ok=True);f.write_text(s)
    def commit(self,m):self.git("add","-A");self.git("commit","-qm",m);return self.git("rev-parse","HEAD")
    def check(self,p,java,exe):
        self.git("reset","-q","--hard",self.old);self.write(p,"updated");current=self.commit("change")
        self.assertEqual(M.unchanged(self.root,self.old,current,"java"),java)
        self.assertEqual(M.unchanged(self.root,self.old,current,"exe"),exe)
    def test_lua_only(self):self.check("etc/Distribution/game-scripts/a.lua",True,True)
    def test_native_only(self):self.check("VeraInternal/a.cpp",True,True)
    def test_verainternal_jni_only(self):self.check("VeraInternal/jni/a.cpp",True,False)
    def test_launcher_only(self):self.check("Launcher/a.cpp",True,False)
    def test_auth_service_changes_java_lane(self):self.check("etc/Distribution/auth-service/worker.js",False,True)
    def test_publisher_only(self):self.check("etc/publishing/Compose-PantryDeliveryProvenance.ps1",True,True)
    def test_signed_cdn_publisher_change_does_not_recompile_java_or_exe(self):
        self.check("etc/Distribution/tooling/revengine_pipeline.py",True,True)
    def test_other_runtime_tool_changes_still_invalidate_compiler_proofs(self):
        self.check("etc/Distribution/tooling/sync_consumer_contract.py",False,False)
    def test_publisher_exclusion_is_exact(self):
        for lane in ("java","exe"):
            paths=M.protected_paths(lane,self.root)
            self.assertIn("etc/Distribution/tooling",paths)
            self.assertIn(":(top,exclude)etc/Distribution/tooling/revengine_pipeline.py",paths)
            self.assertNotIn(":(top,exclude)etc/Distribution/tooling",paths)
    def test_launcher_gate_cannot_enroll_an_excluded_publisher_path(self):
        self.write("etc/devtools/RevEngineReleaseGate.py","SOURCES=('Launcher','etc/Distribution/tooling','etc/devtools/RevEngineReleaseGate.py')\n")
        now=self.commit("gate claims publisher as compiler input")
        self.assertFalse(M.unchanged(self.root,now,now,"exe"))
    def test_signer_or_shared_changed(self):
        self.check("etc/security/signing/signer.json",False,False)
        self.check("VeraInternal/jni/Core/Runtime/SrcVersionBlob.hpp",True,False)
    def test_deletion_rejected(self):
        (self.root/"Launcher/a.cpp").unlink();now=self.commit("deleted");self.assertFalse(M.unchanged(self.root,self.old,now,"exe"))
    def test_forged_or_missing_source(self):
        self.assertFalse(M.unchanged(self.root,"0"*40,self.old,"java"));self.assertFalse(M.unchanged(self.root,self.old,"f"*40,"exe"))
    def test_launcher_compiler_gate_and_toolchain_changes_are_not_reusable(self):
        for path in ("etc/devtools/RevEngineReleaseGate.py","etc/devtools/ToolchainEnv.cmd",
                     "etc/publishing/Initialize-LocalPantrySigner.ps1","etc/publishing/Assert-FrozenBootstrap.ps1",".gitattributes"):
            with self.subTest(path=path):self.check(path,True,False)
    def test_launcher_new_gate_source_is_fail_closed_without_policy_expansion(self):
        self.write("etc/devtools/RevEngineReleaseGate.py","SOURCES=('Launcher','new/hidden-build-input')\n")
        now=self.commit("new-gate-owner")
        self.assertFalse(M.unchanged(self.root,now,now,"exe"))
        self.assertTrue(M.unchanged(self.root,now,now,"java"))
    def test_divergent_branch_rejected(self):
        self.git("checkout","-qb","other",self.old);self.write("etc/Distribution/game-scripts/a.lua","branch");other=self.commit("branch")
        self.git("checkout","-q","main");self.write("etc/Distribution/game-scripts/a.lua","current");now=self.commit("current")
        self.assertFalse(M.unchanged(self.root,other,now,"java"))
if __name__=="__main__":unittest.main()
