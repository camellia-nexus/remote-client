# KCP transport dependency

This directory contains the buildable source of `kcp-sys` at rustdesk-org revision
`32a6c09fc6223f54aea83981a6aa8995931d29be` and its KCP C dependency at
`7f9805887b0909c52c825925f123e7a84da37167`. Both upstream MIT licenses are included.
Camellia Remote applies the endpoint configuration factory and limits writes
waiting behind unacknowledged data. The client uses a 128-segment send window and
two pending writes of at most 32 KiB each. The packet format and handshake are unchanged.
