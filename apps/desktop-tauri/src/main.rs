use std::ffi::CString;
use std::os::raw::c_char;

#[link(name = "executorch_jni")]
extern "C" {
    fn mcoreai_verify_and_load_pte(pte_path: *const c_char, expected_sha256: *const c_char) -> i32;
}

fn main() {
    let path = CString::new("../../mcore-models/artifacts/mcoreai_embed_xnnpack.pte").unwrap();
    let sha = CString::new("7603c0ab0e55fe23d9689fbfbeedc98cf27500f127d9dbe51b71547839b5b8da").unwrap();
    let status = unsafe { mcoreai_verify_and_load_pte(path.as_ptr(), sha.as_ptr()) };
    println!("[MCOREAI-TAURI] Native .pte FFI load status: {}", status);
}
