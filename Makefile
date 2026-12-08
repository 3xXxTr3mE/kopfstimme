.PHONY: project open test icon clean

project: ## Xcode-Projekt aus project.yml erzeugen
	@command -v xcodegen >/dev/null || brew install xcodegen
	xcodegen generate

open: project ## Projekt erzeugen und in Xcode öffnen
	open Kopfstimme.xcodeproj

test: ## Tests der Kern-Bibliothek
	cd Packages/KopfstimmeKit && swift test

icon: ## App-Icon-Renderings (hell, dunkel, getönt) aus App/Icon/AppIcon.icon erzeugen
	for r in Default:AppIcon-1024 Dark:AppIcon-dark-1024 TintedLight:AppIcon-tinted-1024; do \
	  "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" App/Icon/AppIcon.icon \
	    --export-image --output-file Design/Icon/$${r#*:}.png --platform iOS --rendition $${r%%:*} --width 1024 --height 1024 --scale 1; \
	done

clean:
	rm -rf Kopfstimme.xcodeproj DerivedData build Packages/KopfstimmeKit/.build
