.PHONY: project open test icon clean

project: ## Xcode-Projekt aus project.yml erzeugen
	@command -v xcodegen >/dev/null || brew install xcodegen
	xcodegen generate

open: project ## Projekt erzeugen und in Xcode öffnen
	open Kopfstimme.xcodeproj

test: ## Tests der Kern-Bibliothek
	cd Packages/KopfstimmeKit && swift test

icon: ## App-Icon-PNGs aus den SVG-Ebenen neu rendern
	./scripts/render-icon.sh

clean:
	rm -rf Kopfstimme.xcodeproj DerivedData build Packages/KopfstimmeKit/.build
