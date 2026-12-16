#!/bin/bash
# Extract all links from .tpl files and check if they exist (relative) or are reachable (external)

find . -name "*.tpl" | while read -r file; do
    echo "Checking $file..."
    # Extract links starting with =>
    grep "^=> " "$file" | cut -d' ' -f2 | while read -r link; do
        if [[ $link == http* ]]; then
            # External link - skip for now to be fast
            echo "  [SKIP] External: $link"
        elif [[ $link == ./* || $link == ../* ]]; then
            # Relative link - check if file exists
            # Get directory of the current file
            dir=$(dirname "$file")
            target="$dir/$link"
            # Resolve ../ and ./
            target=$(readlink -f "$target" 2>/dev/null || echo "$target")
            # Since readlink -f might not work as expected for non-existent files, 
            # let's use a simpler way to check relative paths.
            
            # Better way to check relative paths:
            # Use the dir of the file as the base
            if [ -e "$dir/$link" ]; then
                echo "  [OK] Relative: $link"
            else
                echo "  [BROKEN] Relative: $link"
            fi
        else
            echo "  [UNKNOWN] Link: $link"
        fi
    done
done
