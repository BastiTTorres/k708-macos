# Con solo las Command Line Tools, Swift Testing no está en la ruta de búsqueda por defecto.
CLT = /Library/Developer/CommandLineTools/Library/Developer
ifneq ($(findstring CommandLineTools,$(shell xcode-select -p)),)
TESTFLAGS = -Xswiftc -F$(CLT)/Frameworks -Xlinker -F$(CLT)/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Frameworks -Xlinker -rpath -Xlinker $(CLT)/usr/lib
endif

.PHONY: build test list read app dist clean
VERSION = $(shell plutil -extract CFBundleShortVersionString raw App/Info.plist)
ZIP = K708-$(VERSION)-arm64.zip
build:
	swift build
test:
	swift test $(TESTFLAGS)
list: build
	.build/debug/k708 list
read: build
	.build/debug/k708 read
# La firma es local: al recompilar, macOS puede volver a pedir el permiso de la app.
app:
	swift build -c release --product K708App
	rm -rf build/K708.app
	mkdir -p build/K708.app/Contents/MacOS build/K708.app/Contents/Resources
	cp App/K708.icns build/K708.app/Contents/Resources/K708.icns
	cp App/Info.plist build/K708.app/Contents/Info.plist
	cp LICENSE THIRD-PARTY.md build/K708.app/Contents/Resources/
	cp .build/release/K708App build/K708.app/Contents/MacOS/K708
# Sin símbolos locales: contienen las rutas de la carpeta donde se compiló.
	strip -Sx build/K708.app/Contents/MacOS/K708
# Runtime reforzado: impide inyectar bibliotecas en una app con Monitorización de entrada.
	codesign --force --options runtime --sign - build/K708.app
	codesign --verify --strict build/K708.app
# Zip para publicar, solo Apple Silicon. No está notarizado.
dist: app
	lipo build/K708.app/Contents/MacOS/K708 -verify_arch arm64
	! LC_ALL=C grep -aqE '/Users/|/private/' build/K708.app/Contents/MacOS/K708
	mkdir -p dist
	rm -f dist/$(ZIP) dist/$(ZIP).sha256
	ditto -c -k --norsrc --noextattr --keepParent build/K708.app dist/$(ZIP)
	cd dist && shasum -a 256 $(ZIP) > $(ZIP).sha256
clean:
	rm -rf .build k708probe

# Prototipo original en C, como referencia.
k708probe: k708probe.c
	clang -Wall -Wextra -Werror -O2 $< -framework IOKit -framework CoreFoundation -o $@
