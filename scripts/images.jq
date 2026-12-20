# Translate the three image settings into the profile consumed by Nix and CI.
def repository:
  if type == "string" and length <= 255 and
    test("\\A(?:[a-z0-9]+(?:[.-][a-z0-9]+)*(?::[0-9]+)?/)?[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*(?:/[a-z0-9]+(?:(?:[._]|__|-+)[a-z0-9]+)*)*\\z")
  then . else error("IMAGE_REPOSITORY must be a lowercase container repository") end;

def tag:
  if type == "string" and test("\\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}\\z")
  then . else error("IMAGE_TAG including its variant suffix must be a valid tag of at most 128 characters") end;

def suffix($variant): if $variant == "production" then "" else "-" + $variant end;
def image_tag($variant): (.["image-tag"] + suffix($variant)) | tag;
def output($variant): .project + suffix($variant);
def image($variant): .["image-name"] + ":" + image_tag($variant);

def defaulted($default): if . == null or . == "" then $default else . end;
def profile($project):
  if $project != "drupal" and $project != "farmos" then error("Expected drupal or farmos") else . end |
  if (.project // $project) != $project then error("Wrong project for these build inputs") else . end |
  ($project == "drupal") as $drupal |
  (if $drupal then ["runtime","devtools"] else ["production","runtime","devtools"] end) as $allowed |
  (.variants | defaulted($allowed) |
    if type == "string" then split(",") | map(gsub("^\\s+|\\s+$";"")) else . end) as $variants |
  if ($variants | type) != "array" or ($variants | length) == 0 or
     ($variants | unique | length) != ($variants | length) or ($variants - $allowed) != []
  then error("IMAGE_VARIANTS must contain distinct values from " + ($allowed | join(","))) else . end |
  {project: $project,
   "image-name": (.["image-name"] | defaulted(if $drupal then "local/drupal" else "ghcr.io/wotnak/farmos" end) | repository),
   "image-tag": (.["image-tag"] | defaulted(if $drupal then "latest" else null end) | tag),
   variants: ($allowed - ($allowed - $variants))} |
  .["image-tag"] as $base |
  if any(.variants[]; ($base + suffix(.) | length) > 128)
  then error("IMAGE_TAG plus variant suffix exceeds 128 characters") else . end;

def from_environment($project):
  {"image-name":env.IMAGE_REPOSITORY, "image-tag":env.IMAGE_TAG, variants:env.IMAGE_VARIANTS} | profile($project);

def registry:
  split("/") as $parts |
  if ($parts|length) > 1 and ($parts[0] | test("[.:]|^localhost$")) then $parts[0] else "docker.io" end;

def plan:
  . as $p |
  (if .project == "drupal" then [{group:"drupal", variants:.variants}]
   else [.variants[] | {group:., variants:[.]}] end) as $groups |
  {repository:.["image-name"], registry:(.["image-name"] | registry),
   matrix:{include:[$groups[] |
     {group:.group,
      images:(reduce .variants[] as $v ({}; . + {($p|output($v)):($p|image_tag($v))}))}]}};

def discover($project; $selected):
  if $project != "drupal" and $project != "farmos" then error("Expected drupal or farmos") else . end |
  if type != "array" or any(.[]; (.environments|type) != "array") then error("Invalid environment listing") else . end |
  [.[] | .environments[].name |
   if type != "string" or test("^\\s*$|[[:cntrl:]]") then error("Invalid GitHub environment name") else . end |
   select(test("^drupal(-|$)"; "i") == ($project == "drupal"))] |
  if (unique_by(ascii_downcase)|length) != length then error("Duplicate GitHub environment") else . end |
  if length == 0 then
    if $project == "drupal" and $selected == "" then ["drupal"]
    elif $project == "farmos" then error("Configure a farmOS GitHub Environment with IMAGE_TAG before building images.")
    else . end
  else . end |
  map(select($selected == "" or ascii_downcase == ($selected|ascii_downcase))) |
  if length == 0 then error("The selected environment does not exist for this project.")
  else {include:map({environment:.})} end;
