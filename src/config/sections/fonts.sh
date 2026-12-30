# The [[fonts]] section of dotyard.conf: the fonts of this machine that have the icons
# of Nerd Fonts in them. install-fonts.sh installs them.

# Every font in the releases of github.com/ryanoasis/nerd-fonts, as of version 3.5.1.
# Each line has, with a space between:
#   1. the name, which is also the name of the release file
#   2. the package in Arch's own repos
#   3. the cask of Homebrew
#   4. what the names of its files start with, as a pattern for grep
# A - means that there is none. Debian, Ubuntu and Fedora have no packages for these.
#
# Monaspace is the one font whose makers put the icons in themselves. Its packages here
# are theirs. Programs know those as "Monaspace Neon NF", and the version of Nerd Fonts
# as "MonaspiceNe Nerd Font".
NERD_FONTS="0xProto ttf-0xproto-nerd font-0xproto-nerd-font 0xProtoNerdFont
3270 ttf-3270-nerd font-3270-nerd-font 3270NerdFont
AdwaitaMono ttf-adwaitamono-nerd font-adwaita-mono-nerd-font AdwaitaMonoNerdFont
Agave ttf-agave-nerd font-agave-nerd-font AgaveNerdFont
AnnotationMono ttf-annotationmono-nerd font-annotationmono-nerd-font AnnotationMNerdFont
AnonymousPro ttf-anonymouspro-nerd font-anonymice-nerd-font AnonymiceProNerdFont
Arimo ttf-arimo-nerd font-arimo-nerd-font ArimoNerdFont
AtkinsonHyperlegibleMono otf-atkinsonhyperlegiblemono-nerd font-atkynson-mono-nerd-font AtkynsonMonoNerdFont
AurulentSansMono otf-aurulent-nerd font-aurulent-sans-mono-nerd-font AurulentSansMNerdFont
BigBlueTerminal ttf-bigblueterminal-nerd font-bigblue-terminal-nerd-font BigBlueTerm[A-Za-z0-9]*NerdFont
BitstreamVeraSansMono ttf-bitstream-vera-mono-nerd font-bitstream-vera-sans-mono-nerd-font BitstromWeraNerdFont
CascadiaCode ttf-cascadia-code-nerd font-caskaydia-cove-nerd-font CaskaydiaCoveNerdFont
CascadiaMono ttf-cascadia-mono-nerd font-caskaydia-mono-nerd-font CaskaydiaMonoNerdFont
CodeNewRoman otf-codenewroman-nerd font-code-new-roman-nerd-font CodeNewRomanNerdFont
ComicShannsMono otf-comicshanns-nerd font-comic-shanns-mono-nerd-font ComicShannsMonoNerdFont
CommitMono otf-commit-mono-nerd font-commit-mono-nerd-font CommitMonoNerdFont
Cousine ttf-cousine-nerd font-cousine-nerd-font CousineNerdFont
D2Coding ttf-d2coding-nerd font-d2coding-nerd-font D2KodingLigatureNerdFont
DaddyTimeMono ttf-daddytime-mono-nerd font-daddy-time-mono-nerd-font DaddyTimeMonoNerdFont
DejaVuSansMono ttf-dejavu-nerd font-dejavu-sans-mono-nerd-font DejaVuSansMNerdFont
DepartureMono - font-departure-mono-nerd-font DepartureMonoNerdFont
DroidSansMono otf-droid-nerd font-droid-sans-mono-nerd-font DroidSansMNerdFont
EnvyCodeR ttf-envycoder-nerd font-envy-code-r-nerd-font EnvyCodeRNerdFont
FantasqueSansMono ttf-fantasque-nerd font-fantasque-sans-mono-nerd-font FantasqueSansMNerdFont
FiraCode ttf-firacode-nerd font-fira-code-nerd-font FiraCodeNerdFont
FiraMono otf-firamono-nerd font-fira-mono-nerd-font FiraMonoNerdFont
GeistMono otf-geist-mono-nerd font-geist-mono-nerd-font GeistMonoNerdFont
Go-Mono ttf-go-nerd font-go-mono-nerd-font GoMonoNerdFont
Gohu ttf-gohu-nerd font-gohufont-nerd-font GohuFont[A-Za-z0-9]*NerdFont
GoogleSansCode ttf-googlesanscode-nerd font-googlesanscode-nerd-font GoogleSansCodeNerdFont
Hack ttf-hack-nerd font-hack-nerd-font HackNerdFont
Hasklig otf-hasklig-nerd font-hasklug-nerd-font HasklugNerdFont
HeavyData ttf-heavydata-nerd font-heavy-data-nerd-font HeavyDataNerdFont
Hermit otf-hermit-nerd font-hurmit-nerd-font HurmitNerdFont
iA-Writer ttf-iawriter-nerd font-im-writing-nerd-font iMWriting[A-Za-z0-9]*NerdFont
IBMPlexMono ttf-ibmplex-mono-nerd font-blex-mono-nerd-font BlexMonoNerdFont
Inconsolata ttf-inconsolata-nerd font-inconsolata-nerd-font InconsolataNerdFont
InconsolataGo ttf-inconsolata-go-nerd font-inconsolata-go-nerd-font InconsolataGoNerdFont
InconsolataLGC ttf-inconsolata-lgc-nerd font-inconsolata-lgc-nerd-font InconsolataLGCNerdFont
IntelOneMono ttf-intone-nerd font-intone-mono-nerd-font IntoneMonoNerdFont
Iosevka ttf-iosevka-nerd font-iosevka-nerd-font IosevkaNerdFont
IosevkaTerm ttf-iosevkaterm-nerd font-iosevka-term-nerd-font IosevkaTermNerdFont
IosevkaTermSlab ttf-iosevkatermslab-nerd font-iosevka-term-slab-nerd-font IosevkaTermSlabNerdFont
JetBrainsMono ttf-jetbrains-mono-nerd font-jetbrains-mono-nerd-font JetBrainsMonoNerdFont
Lekton ttf-lekton-nerd font-lekton-nerd-font LektonNerdFont
LiberationMono ttf-liberation-mono-nerd font-liberation-nerd-font Literation[A-Za-z0-9]*NerdFont
Lilex ttf-lilex-nerd font-lilex-nerd-font LilexNerdFont
MartianMono ttf-martian-mono-nerd font-martian-mono-nerd-font MartianMonoNerdFont
Meslo ttf-meslo-nerd font-meslo-lg-nerd-font MesloLG[A-Za-z0-9]*NerdFont
Monaspace otf-monaspace-nerdfonts font-monaspace-nf Monaspace[A-Za-z]*NF
Monofur ttf-monofur-nerd font-monofur-nerd-font MonofurNerdFont
Monoid ttf-monoid-nerd font-monoid-nerd-font MonoidNerdFont
Mononoki ttf-mononoki-nerd font-mononoki-nerd-font MononokiNerdFont
MPlus ttf-mplus-nerd font-m+-nerd-font M+[A-Za-z0-9]*NerdFont
NerdFontsSymbolsOnly ttf-nerd-fonts-symbols font-symbols-only-nerd-font SymbolsNerdFont
Noto ttf-noto-nerd font-noto-nerd-font Noto[A-Za-z0-9]*NerdFont
OpenDyslexic otf-opendyslexic-nerd font-opendyslexic-nerd-font OpenDyslexicNerdFont
Overpass otf-overpass-nerd font-overpass-nerd-font OverpassNerdFont
ProFont ttf-profont-nerd font-profont-nerd-font ProFont[A-Za-z0-9]*NerdFont
ProggyClean ttf-proggyclean-nerd font-proggy-clean-tt-nerd-font ProggyClean[A-Za-z0-9]*NerdFont
Recursive ttf-recursive-nerd font-recursive-mono-nerd-font RecMono[A-Za-z0-9]*NerdFont
RobotoMono ttf-roboto-mono-nerd font-roboto-mono-nerd-font RobotoMonoNerdFont
ShareTechMono ttf-sharetech-mono-nerd font-shure-tech-mono-nerd-font ShureTechMonoNerdFont
SourceCodePro ttf-sourcecodepro-nerd font-sauce-code-pro-nerd-font SauceCodeProNerdFont
SpaceMono ttf-space-mono-nerd font-space-mono-nerd-font SpaceMonoNerdFont
Terminus ttf-terminus-nerd font-terminess-ttf-nerd-font TerminessNerdFont
Tinos ttf-tinos-nerd font-tinos-nerd-font TinosNerdFont
Ubuntu ttf-ubuntu-nerd font-ubuntu-nerd-font UbuntuNerdFont
UbuntuMono ttf-ubuntu-mono-nerd font-ubuntu-mono-nerd-font UbuntuMonoNerdFont
UbuntuSans - font-ubuntu-sans-nerd-font UbuntuSansNerdFont
VictorMono ttf-victor-mono-nerd font-victor-mono-nerd-font VictorMonoNerdFont
ZedMono ttf-zed-mono-nerd font-zed-mono-nerd-font ZedMonoNerdFont"

# Checks one line of [[fonts]]: nerd = one or more names.
# Argument 1: the section in brackets, for the message.
# Sets: LINE_MISTAKE when the line is wrong.
check_line_of_section_fonts() {
  local font_name
  local -a font_names
  if [[ $LINE_KEY != nerd ]]; then
    set_unknown_key_mistake "$1" "nerd"
    return 0
  fi
  # One array item per word, as in find_platform_mistake.
  read -r -a font_names <<<"$LINE_VALUE"
  for font_name in "${font_names[@]}"; do
    if ! is_nerd_font "$font_name"; then
      set_unknown_font_mistake "$font_name"
      return 0
    fi
  done
}

# Says whether Nerd Fonts has a font with exactly this name.
# Argument 1: the name, one word.
is_nerd_font() {
  [[ $'\n'$NERD_FONTS == *$'\n'"$1 "* ]]
}

# Reports a font that doesn't exist, with the names that look most like it.
# Argument 1: the name.
# Sets: LINE_MISTAKE.
set_unknown_font_mistake() {
  local closest_names
  closest_names="$(print_closest_nerd_fonts "$1")"
  LINE_MISTAKE="Nerd Fonts has no font called $1"
  if [[ -n $closest_names ]]; then
    LINE_MISTAKE+="; the closest: $closest_names"
  fi
  LINE_MISTAKE+=" (all names: https://github.com/ryanoasis/nerd-fonts/releases/latest)"
}

# Prints the fonts whose names look most like a wrong one, at most five, with commas
# between. Those are the ones with the wrong name in them, or that start with the most
# of the same letters. Capitals and other characters don't count: fira-code gives
# FiraCode. Nothing when no name has three letters the same.
# Argument 1: the wrong name.
print_closest_nerd_fonts() {
  awk -v wanted="${1//[!A-Za-z0-9]/}" '
    BEGIN { wanted = tolower(wanted) }
    {
      name = tolower($1)
      gsub(/[^a-z0-9]/, "", name)
      same_letters = 0
      while (same_letters < length(wanted) &&
        substr(name, same_letters + 1, 1) == substr(wanted, same_letters + 1, 1)) same_letters++
      if (index(name, wanted) > 0) same_letters = length(wanted)
      if (same_letters < 3 || same_letters < most_letters) next
      if (same_letters > most_letters) {
        most_letters = same_letters
        closest_names = ""
        count = 0
      }
      count++
      if (count <= 5) closest_names = closest_names (count > 1 ? ", " : "") $1
    }
    END { print closest_names }' <<<"$NERD_FONTS"
}
