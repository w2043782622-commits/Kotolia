package main

import (
	"context"
	"os"

	"github.com/willscott/go-nfs-client/nfs"
	"github.com/willscott/go-nfs-client/nfs/rpc"
	"github.com/willscott/go-nfs-client/nfs/xdr"
)

// Enumerate a snapshot without the upstream directory cache. Some appliances
// omit "." or synthesize its mtime, so waiting for matching attributes can loop.
func directory(ctx context.Context, v *nfs.Target, cred rpc.Auth, folder string) ([]os.FileInfo, error) {
	_, fh, err := v.Lookup(folder)
	if err != nil {
		return nil, err
	}
	request := struct {
		rpc.Header
		Directory        []byte
		Offset, Verifier uint64
		Names, Total     uint32
	}{rpc.Header{Rpcvers: 2, Prog: nfs.Nfs3Prog, Vers: nfs.Nfs3Vers, Proc: nfs.NFSProc3ReadDirPlus, Cred: cred, Verf: rpc.AuthNull}, fh, 0, 0, 16384, 65536}
	var items []os.FileInfo
	for len(items) < 50000 {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		result, err := v.Client.Call(&request)
		if err != nil {
			return nil, err
		}
		status, err := xdr.ReadUint32(result)
		if err != nil || status != 0 {
			return nil, denied
		}
		var attr nfs.PostOpAttr
		if xdr.Read(result, &attr) != nil || xdr.Read(result, &request.Verifier) != nil {
			return nil, invalid
		}
		last := request.Offset
		for {
			follows, err := xdr.ReadUint32(result)
			if err != nil {
				return nil, err
			}
			if follows == 0 {
				break
			}
			var item nfs.EntryPlus
			if err := xdr.Read(result, &item); err != nil {
				return nil, err
			}
			request.Offset = item.Cookie
			if item.Attr.IsSet && item.FileName != "." && item.FileName != ".." {
				items = append(items, &item)
			}
		}
		eof, err := xdr.ReadUint32(result)
		if err != nil {
			return nil, err
		}
		if eof != 0 {
			return items, nil
		}
		if last == request.Offset {
			return nil, invalid
		}
	}
	return nil, unsupported
}
