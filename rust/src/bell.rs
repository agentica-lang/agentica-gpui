//! Two sockets that are joined, so that a task can wait for a byte: Agentica waits on a descriptor of any kind on Linux and
//! macOS, and only on a socket of Winsock on Windows.

use std::io;
#[cfg(windows)]
use std::net::{Ipv4Addr, TcpListener};
#[cfg(unix)]
use std::os::fd::AsRawFd;
#[cfg(windows)]
use std::os::windows::io::AsRawSocket;

#[cfg(windows)]
pub use std::net::TcpStream as End;
#[cfg(unix)]
pub use std::os::unix::net::UnixStream as End;

#[cfg(unix)]
pub fn pair() -> io::Result<(End, End)> {
    End::pair()
}

#[cfg(windows)]
pub fn pair() -> io::Result<(End, End)> {
    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))?;
    let ringer = End::connect(listener.local_addr()?)?;
    ringer.set_nodelay(true)?;
    // Any program of this machine may connect to the port.
    loop {
        let (bell, from) = listener.accept()?;
        if from == ringer.local_addr()? {
            return Ok((bell, ringer));
        }
    }
}

/// What `Native.wait_readable` takes.
#[cfg(unix)]
pub fn descriptor(end: &End) -> i64 {
    end.as_raw_fd().into()
}

#[cfg(windows)]
pub fn descriptor(end: &End) -> i64 {
    // Windows gives handles of 32 bits. The VM refuses -1.
    end.as_raw_socket().try_into().unwrap_or(-1)
}
