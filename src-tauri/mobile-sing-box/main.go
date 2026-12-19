package main

import "C"

import (
	"context"
	"math"
	"net/netip"
	"os"
	"runtime/cgo"
	"sync"
	"unsafe"

	"github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/common/process"
	"github.com/sagernet/sing-box/experimental/libbox/platform"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing-tun"
	"github.com/sagernet/sing/common/control"
	"github.com/sagernet/sing/common/json"
	"github.com/sagernet/sing/common/logger"
	"github.com/sagernet/sing/common/x/list"
	"github.com/sagernet/sing/service"
	"golang.org/x/sys/unix"
)

func writeError(buf *C.char, capacity C.size_t, msg string) {
	if buf == nil || capacity == 0 {
		return
	}
	size := int(math.MaxInt)
	if uint64(capacity) < uint64(math.MaxInt) {
		size = int(capacity)
	}
	if size <= 0 {
		return
	}
	s := unsafe.Slice((*byte)(unsafe.Pointer(buf)), size)
	if len(s) == 1 {
		s[0] = 0
		return
	}
	n := copy(s[:len(s)-1], msg)
	s[n] = 0
}

//export DiehaoSingBoxStart
func DiehaoSingBoxStart(config *C.char, errorBuffer *C.char, errorCapacity C.size_t) (handle C.size_t) {
	defer func() {
		if recover() != nil {
			writeError(errorBuffer, errorCapacity, "sing-box 初始化异常")
			handle = 0
		}
	}()
	if config == nil {
		writeError(errorBuffer, errorCapacity, "sing-box 配置为空")
		return 0
	}
	ctx := include.Context(context.Background())
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(C.GoString(config)))
	if err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	instance, err := box.New(box.Options{Context: ctx, Options: options})
	if err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	defer func() {
		if handle == 0 {
			_ = instance.Close()
		}
	}()
	if err := instance.Start(); err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	return C.size_t(cgo.NewHandle(instance))
}

//export DiehaoSingBoxStartTun
func DiehaoSingBoxStartTun(config *C.char, fileDescriptor C.int, errorBuffer *C.char, errorCapacity C.size_t) (handle C.size_t) {
	defer func() {
		if recover() != nil {
			writeError(errorBuffer, errorCapacity, "sing-box VPN 初始化异常")
			handle = 0
		}
	}()
	if config == nil {
		writeError(errorBuffer, errorCapacity, "sing-box 配置为空")
		return 0
	}
	if fileDescriptor <= 0 {
		writeError(errorBuffer, errorCapacity, "无效的 VPN 文件描述符")
		return 0
	}
	ctx := include.Context(context.Background())
	service.MustRegister[platform.Interface](ctx, newVpnPlatform(int(fileDescriptor)))
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(C.GoString(config)))
	if err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	instance, err := box.New(box.Options{Context: ctx, Options: options})
	if err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	defer func() {
		if handle == 0 {
			_ = instance.Close()
		}
	}()
	if err := instance.Start(); err != nil {
		writeError(errorBuffer, errorCapacity, err.Error())
		return 0
	}
	return C.size_t(cgo.NewHandle(instance))
}

//export DiehaoSingBoxStop
func DiehaoSingBoxStop(rawHandle C.size_t) {
	if rawHandle == 0 {
		return
	}
	defer func() { _ = recover() }()
	handle := cgo.Handle(rawHandle)
	instance, ok := handle.Value().(*box.Box)
	handle.Delete()
	if ok && instance != nil {
		_ = instance.Close()
	}
}

type vpnPlatform struct {
	fd      int
	monitor *vpnInterfaceMonitor
}

func newVpnPlatform(fd int) *vpnPlatform {
	return &vpnPlatform{fd: fd, monitor: &vpnInterfaceMonitor{}}
}

func (p *vpnPlatform) Initialize(networkManager adapter.NetworkManager) error {
	return nil
}

func (p *vpnPlatform) UsePlatformAutoDetectInterfaceControl() bool {
	return false
}

func (p *vpnPlatform) AutoDetectInterfaceControl(fd int) error {
	return nil
}

func (p *vpnPlatform) OpenTun(options *tun.Options, platformOptions option.TunPlatformOptions) (tun.Tun, error) {
	dupFd, err := unix.Dup(p.fd)
	if err != nil {
		return nil, os.NewSyscallError("dup tun fd", err)
	}
	options.FileDescriptor = dupFd
	options.AutoRoute = false
	options.StrictRoute = false
	tunInterface, err := tun.New(*options)
	if err != nil {
		_ = unix.Close(dupFd)
		return nil, err
	}
	return tunInterface, nil
}

func (p *vpnPlatform) CreateDefaultInterfaceMonitor(logger logger.Logger) tun.DefaultInterfaceMonitor {
	return p.monitor
}

func (p *vpnPlatform) Interfaces() ([]adapter.NetworkInterface, error) {
	return nil, nil
}

func (p *vpnPlatform) UnderNetworkExtension() bool {
	return false
}

func (p *vpnPlatform) IncludeAllNetworks() bool {
	return false
}

func (p *vpnPlatform) ClearDNSCache() {}

func (p *vpnPlatform) ReadWIFIState() adapter.WIFIState {
	return adapter.WIFIState{}
}

func (p *vpnPlatform) SystemCertificates() []string {
	return nil
}

func (p *vpnPlatform) FindProcessInfo(ctx context.Context, network string, source netip.AddrPort, destination netip.AddrPort) (*process.Info, error) {
	return nil, os.ErrInvalid
}

func (p *vpnPlatform) SendNotification(notification *platform.Notification) error {
	return nil
}

type vpnInterfaceMonitor struct {
	mu          sync.Mutex
	callbacks   list.List[tun.DefaultInterfaceUpdateCallback]
	myInterface string
}

func (m *vpnInterfaceMonitor) Start() error {
	return nil
}

func (m *vpnInterfaceMonitor) Close() error {
	return nil
}

func (m *vpnInterfaceMonitor) DefaultInterface() *control.Interface {
	return nil
}

func (m *vpnInterfaceMonitor) OverrideAndroidVPN() bool {
	return false
}

func (m *vpnInterfaceMonitor) AndroidVPNEnabled() bool {
	return false
}

func (m *vpnInterfaceMonitor) RegisterCallback(callback tun.DefaultInterfaceUpdateCallback) *list.Element[tun.DefaultInterfaceUpdateCallback] {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.callbacks.PushBack(callback)
}

func (m *vpnInterfaceMonitor) UnregisterCallback(element *list.Element[tun.DefaultInterfaceUpdateCallback]) {
	if element == nil {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.callbacks.Remove(element)
}

func (m *vpnInterfaceMonitor) RegisterMyInterface(interfaceName string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.myInterface = interfaceName
}

func (m *vpnInterfaceMonitor) MyInterface() string {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.myInterface
}

func main() {}
