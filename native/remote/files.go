package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/url"
	"os"
	"path"
	"strings"
	"time"

	smb "github.com/cloudsoda/go-smb2"
	"github.com/pkg/sftp"
	"github.com/willscott/go-nfs-client/nfs"
	"github.com/willscott/go-nfs-client/nfs/rpc"
	"golang.org/x/crypto/ssh"
)

func safePath(p string) bool {
	if strings.ContainsAny(p, "\x00\\") || strings.HasPrefix(p, "/") {
		return false
	}
	for _, part := range strings.Split(p, "/") {
		if part == ".." || part == "." {
			return false
		}
	}
	return true
}
func fileVersion(f os.FileInfo) string { return fmt.Sprintf("%d:%d", f.Size(), f.ModTime().Unix()) }
func fileList(q request, folder string, list []os.FileInfo) []entry {
	items := []entry{}
	for _, f := range list {
		name := f.Name()
		if strings.HasPrefix(name, ".") || !safePath(name) || strings.Contains(name, "/") || f.Mode()&os.ModeSymlink != 0 {
			continue
		}
		id := path.Join(folder, name)
		item := entry{Title: name, ID: id, Folder: f.IsDir()}
		if !item.Folder {
			ext := extension(name)
			if ext == "" {
				continue
			}
			item.Source = source(q.Server, id, fileVersion(f), ext)
		}
		items = append(items, item)
	}
	return items
}

// browse answers with one folder, or with whatever a search finds below the root.
func browse(ctx context.Context, q request, read func(id string) ([]entry, error)) (reply, *reader, error) {
	if q.Op == "search" {
		result, err := walk(ctx, q, read)
		return result, nil, err
	}
	items, err := read(q.ID)
	if err != nil {
		return nil, nil, err
	}
	return page(items, q.Start), nil, nil
}
func files(ctx context.Context, q request) (reply, *reader, error) {
	s := q.Server
	address := strings.TrimSpace(s.Address)
	if !strings.Contains(address, "://") {
		address = s.Kind + "://" + address
	}
	u, err := url.Parse(address)
	if err != nil || u.Scheme != s.Kind || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || !safePath(q.ID) {
		return nil, nil, invalid
	}
	root := strings.Trim(u.Path, "/")
	if !safePath(root) {
		return nil, nil, invalid
	}
	if s.Kind == "nfs" {
		// Forgetting the export is a common mistake, so the root itself needs an explicit slash.
		if root == "" && u.Path != "/" {
			return nil, nil, invalid
		}
		return nfsFiles(ctx, q, u, "/"+root)
	}
	port := u.Port()
	if port == "" {
		if s.Kind == "sftp" {
			port = "22"
		} else {
			port = "445"
		}
	}
	addr := net.JoinHostPort(u.Hostname(), port)
	conn, err := (&net.Dialer{}).DialContext(ctx, "tcp", addr)
	if err != nil {
		return nil, nil, err
	}
	deadline, _ := ctx.Deadline()
	conn.SetDeadline(deadline)
	var cleanup []func()
	cleanup = append(cleanup, func() { conn.Close() })
	closeAll := func() {
		conn.SetDeadline(time.Now().Add(2 * time.Second))
		for i := len(cleanup) - 1; i >= 0; i-- {
			cleanup[i]()
		}
	}
	owned := true
	defer func() {
		if owned {
			closeAll()
		}
	}()
	var f io.ReaderAt
	var info os.FileInfo
	if s.Kind == "sftp" {
		var pending hostKey
		cfg := &ssh.ClientConfig{User: s.User, Auth: []ssh.AuthMethod{ssh.Password(s.Secret)}, HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			pin := ssh.FingerprintSHA256(key)
			if s.Pin == "" {
				pending = hostKey(pin)
				return pending
			}
			if pin != s.Pin {
				return denied
			}
			return nil
		}}
		c, ch, r, e := ssh.NewClientConn(conn, addr, cfg)
		if pending != "" {
			return nil, nil, pending
		}
		if e != nil {
			return nil, nil, denied
		}
		client := ssh.NewClient(c, ch, r)
		cleanup = append(cleanup, func() { client.Close() })
		fs, e := sftp.NewClient(client)
		if e != nil {
			return nil, nil, e
		}
		cleanup = append(cleanup, func() { fs.Close() })
		name := path.Join("/", root, q.ID)
		if q.Op != "open" {
			return browse(ctx, q, func(id string) ([]entry, error) {
				entries, e := fs.ReadDir(path.Join("/", root, id))
				return fileList(q, id, entries), e
			})
		}
		file, e := fs.Open(name)
		if e != nil {
			return nil, nil, e
		}
		cleanup = append(cleanup, func() { file.Close() })
		f = file
		info, err = file.Stat()
	} else {
		user, domain := s.User, ""
		if d, n, ok := strings.Cut(user, "\\"); ok {
			domain, user = d, n
		}
		d := smb.Dialer{Initiator: &smb.NTLMInitiator{User: user, Domain: domain, Password: s.Secret}}
		session, e := d.DialConn(ctx, conn, addr)
		if e != nil {
			return nil, nil, denied
		}
		cleanup = append(cleanup, func() { session.Logoff() })
		mounts := map[string]*smb.Share{}
		locate := func(id string) (*smb.Share, string, error) {
			share, name, _ := strings.Cut(path.Join(root, id), "/")
			fs := mounts[share]
			if fs == nil {
				var e error
				if fs, e = session.Mount(share); e != nil {
					return nil, "", e
				}
				mounts[share] = fs
				cleanup = append(cleanup, func() { fs.Umount() })
			}
			return fs, strings.ReplaceAll(name, "/", "\\"), nil
		}
		if q.Op != "open" {
			return browse(ctx, q, func(id string) ([]entry, error) {
				if root == "" && id == "" {
					shares, e := session.ListSharenames()
					var items []entry
					for _, share := range shares {
						if safePath(share) && !strings.HasSuffix(share, "$") {
							items = append(items, entry{ID: share, Title: share, Folder: true})
						}
					}
					return items, e
				}
				fs, name, e := locate(id)
				if e != nil {
					return nil, e
				}
				entries, e := fs.ReadDir(name)
				return fileList(q, id, entries), e
			})
		}
		if root == "" && q.ID == "" {
			return nil, nil, invalid
		}
		fs, name, e := locate(q.ID)
		if e != nil {
			return nil, nil, e
		}
		file, e := fs.Open(name)
		if e != nil {
			return nil, nil, e
		}
		cleanup = append(cleanup, func() { file.Close() })
		f = file
		info, err = file.Stat()
	}
	if err != nil {
		return nil, nil, err
	}
	owned = false
	conn.SetDeadline(time.Time{})
	return nil, &reader{length: info.Size(), validator: fileVersion(info), close: closeAll, read: func(b []byte, off int64) error {
		conn.SetDeadline(time.Now().Add(18 * time.Second))
		defer conn.SetDeadline(time.Time{})
		return readAt(f, b, off)
	}}, nil
}

// NFSv3 uses the server's export permissions and an unprivileged anonymous identity.
func nfsFiles(ctx context.Context, q request, u *url.URL, root string) (reply, *reader, error) {
	// A specified port serves both MOUNT and NFS. Otherwise use the port mapper.
	var m *nfs.Mount
	var err error
	if u.Port() == "" {
		m, err = nfs.DialMount(u.Hostname(), 0)
	} else {
		var client *rpc.Client
		client, err = rpc.DialTCP("tcp", u.Host, false)
		m = &nfs.Mount{Client: client}
	}
	if err != nil {
		return nil, nil, err
	}
	auth := rpc.NewAuthUnix("kotolia", 65534, 65534).Auth()
	v, err := m.Mount(root, auth)
	if err != nil {
		m.Close()
		return nil, nil, err
	}
	closeAll := func() {
		if v.Client != m.Client {
			v.Close()
		}
		m.Unmount()
		m.Close()
	}
	if q.Op != "open" {
		defer closeAll()
		return browse(ctx, q, func(id string) ([]entry, error) {
			entries, err := directory(ctx, v, auth, id)
			return fileList(q, id, entries), err
		})
	}
	info, _, err := v.Lookup(q.ID)
	if err != nil {
		closeAll()
		return nil, nil, err
	}
	f, err := v.Open(q.ID)
	if err != nil {
		closeAll()
		return nil, nil, err
	}
	return nil, &reader{length: info.Size(), validator: fileVersion(info), close: closeAll, read: func(b []byte, off int64) error {
		return readAt(f, b, off)
	}}, nil
}
