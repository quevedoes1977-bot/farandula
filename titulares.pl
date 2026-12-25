#!/usr/bin/perl
# Recoge titulares de farándula y añade foto libre y biografía de Wikipedia. Escribe titulares.json
use strict; use warnings; use utf8;
use Encode qw(decode encode); use JSON::PP; use Time::Local qw(timegm);

my @FUENTES = (
  ['20minutos',     'España',      'https://www.20minutos.es/rss/gente/'],
  ['La Vanguardia', 'España',      'https://www.lavanguardia.com/rss/gente.xml'],
  ['El País',       'España',      'https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/gente/portada'],
  ['Teleshow',      'Argentina',   'https://www.infobae.com/arc/outboundfeeds/rss/category/teleshow/'],
  ['Quién',         'México',      'https://www.quien.com/rss'],
  ['El Nuevo Día',  'Puerto Rico', 'https://www.elnuevodia.com/arc/outboundfeeds/rss/category/entretenimiento/?outputType=xml'],
);
# Temas que no encajan en una sección ligera
my $EXCLUIR = qr/suicid|asesin|homicid|abus[oa]|violaci|violad|agresi[oó]n sexual|pederast|menor(?:es)? de edad|tiroteo|cad[aá]ver|hor[oó]scopo|loter[ií]a/i;
my ($DIAS, $POR_FUENTE, $TOTAL) = (3, 12, 60);
my %MES; @MES{qw(jan feb mar apr may jun jul aug sep oct nov dec)} = 0..11;

sub zona { my $z = shift // ''; return 0 unless $z =~ /^([+-])(\d\d):?(\d\d)$/; return ($1 eq '-' ? -1 : 1) * ($2*3600 + $3*60) }
sub fecha {
  my $s = shift // '';
  if ($s =~ /(\d{1,2}) ([A-Za-z]{3})\w* (\d{4}) (\d\d):(\d\d)(?::(\d\d))?\s*(\S*)/ && exists $MES{lc $2}) {
    return eval { timegm($6||0,$5,$4,$1,$MES{lc $2},$3) - zona($7) };
  }
  if ($s =~ /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(?::(\d\d))?(?:\.\d+)?(\S*)/) {
    return eval { timegm($6||0,$5,$4,$3,$2-1,$1) - zona($7) };
  }
  return;
}
sub limpia {
  my $s = shift // '';
  $s =~ s/<!\[CDATA\[(.*?)\]\]>/$1/gs;
  for (1..2) {
    $s =~ s/&#x([0-9a-f]+);/chr hex $1/gie; $s =~ s/&#(\d+);/chr $1/ge;
    $s =~ s/&quot;/"/g; $s =~ s/&apos;/'/g; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&nbsp;/ /g; $s =~ s/&amp;/&/g;
  }
  $s =~ s/<[^>]*>//g; $s =~ s/\s+/ /g; $s =~ s/^ | $//g;
  return $s;
}

sub corta {
  my ($s, $n) = @_;
  return $s if length $s <= $n;
  $s = substr($s, 0, $n); $s =~ s{\s+\S*$}{}; $s =~ s{[,;:.\s]+$}{};
  return "$s…";
}

my (@todo, %visto); my $ahora = time; my $bien = 0;
binmode STDERR, ':utf8';
for my $f (@FUENTES) {
  my ($medio, $pais, $url) = @$f;
  open(my $p, '-|', 'curl', '-sfL', '-m', '25', '-A', 'Mozilla/5.0 (compatible; lector RSS)', $url) or next;
  my $x = do { local $/; <$p> }; close $p;
  if (!defined $x || $x !~ /<item[ >]/) { print STDERR "$medio: sin datos\n"; next }
  $x = decode($x =~ /encoding=["']iso-8859-1/i ? 'iso-8859-1' : 'UTF-8', $x);
  my $n = 0;
  my @i;
  while ($x =~ /<item[ >](.*?)<\/item>/gs) {
    my $e = $1;
    my ($t) = $e =~ /<title[^>]*>(.*?)<\/title>/s; my ($l) = $e =~ /<link[^>]*>(.*?)<\/link>/s;
    my ($d) = $e =~ /<(?:pubDate|dc:date)[^>]*>(.*?)<\//s;
    ($t, $l, $d) = map { limpia($_) } $t, $l, $d;
    my $h = fecha($d);
    my ($r) = $e =~ m{<description[^>]*>(.*?)</description>}s; $r = corta(limpia($r), 170);
    next unless length $t > 15 && $l =~ m{^https://[^\s"'<>]+$} && $h;
    next if $h > $ahora + 3600 || $h < $ahora - $DIAS*86400 || $t =~ $EXCLUIR;
    push @i, { t=>$t, u=>$l, m=>$medio, p=>$pais, f=>$h+0, r=>$r };
  }
  for my $o (sort { $b->{f} <=> $a->{f} } @i) {
    next if $visto{lc $o->{t}}++; push @todo, $o; last if ++$n >= $POR_FUENTE;
  }
  $bien++; print STDERR "$medio: $n\n";
}
# Si casi todo falla, se conserva el archivo anterior
die "Muy pocos titulares; no se cambia nada\n" if $bien < 2 || @todo < 5;
@todo = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @todo;
splice @todo, $TOTAL if @todo > $TOTAL;

# --- Personas: Wikipedia (biografía) y Wikimedia Commons (foto con licencia libre) ---
my %ALIAS = ('Pampita'=>'Carolina Ardohain', 'Messi'=>'Lionel Messi', 'Rosalía'=>'Rosalía (cantante)', 'Tini'=>'Tini Stoessel',
  map { $_ => $_ } qw(Shakira Maluma Ozuna Aitana Thalía Madonna Rihanna Beyoncé Zendaya Residente));
my $J = JSON::PP->new->utf8->canonical;
sub pide {
  my ($url, @par) = @_;
  select undef, undef, undef, 0.5;
  my @c = ('curl', '-sSfL', '--retry', '2', '-m', '25', '-A', 'titulares-bot/1.0', '-G', $url);
  while (my ($k, $v) = splice @par, 0, 2) { push @c, '--data-urlencode', encode('UTF-8', "$k=$v") }
  open(my $p, '-|', @c, '--data-urlencode', 'format=json', '--data-urlencode', 'formatversion=2') or return;
  my $x = do { local $/; <$p> }; close $p;
  print STDERR "Fallo ", $? >> 8, " en $url\n" if $?;
  return eval { $J->decode($x) };
}
sub nombres {
  my $t = shift; my @n;
  my $M = qr/\p{Lu}[\p{L}'’-]*\.?/;
  while ($t =~ /($M(?:\s+(?:(?:de la|de los|de|del)\s+)?$M)*)/g) {
    my @w = split /\s+/, $1;
    for my $a (0..$#w) { next unless $w[$a] =~ /^\p{Lu}/;
      for my $b (reverse $a+1..($a+4 > $#w ? $#w : $a+4)) {
        next unless $w[$b] =~ /^\p{Lu}/; push @n, join ' ', @w[$a..$b] } }
    push @n, map { $ALIAS{$_} } grep { $ALIAS{$_} } @w;
  }
  return @n;
}
my $C = {};
if (open(my $q, '<', 'personas.json')) { local $/; $C = eval { $J->decode(<$q>) } || {} }
# Se vuelve a consultar cada 30 días
delete @$C{grep { $ahora - ($C->{$_}{v}||0) > 30*86400 } keys %$C};
my (%falta, @falta);
for my $o (@todo) { for (nombres($o->{t})) { push @falta, $_ unless $C->{$_} || $falta{$_}++ } }
splice @falta, 400 if @falta > 400;
while (my @g = splice @falta, 0, 20) {
  my $d = pide('https://es.wikipedia.org/w/api.php', action=>'query', redirects=>1, titles=>join('|', @g),
    prop=>'extracts|pageimages|pageprops', exintro=>1, explaintext=>1, exlimit=>20, piprop=>'name', pilimit=>20, ppprop=>'wikibase_item|disambiguation');
  next unless $d && $d->{query};
  my %a = map { $_->{from} => $_->{to} } @{$d->{query}{normalized}||[]}, @{$d->{query}{redirects}||[]};
  my %pg = map { $_->{title} => $_ } @{$d->{query}{pages}||[]};
  my %q; # solo personas adultas y grupos musicales
  my @ids = grep { $_ } map { $_->{pageprops}{wikibase_item} } grep { $_->{pageimage} && !exists $_->{pageprops}{disambiguation} } values %pg;
  if (@ids) {
    my $w = pide('https://www.wikidata.org/w/api.php', action=>'wbgetentities', ids=>join('|', @ids), props=>'claims') or next;
    for my $id (@ids) {
      my $c = $w->{entities}{$id}{claims} || {};
      my %tipo = map { ($_->{mainsnak}{datavalue}{value}{id}||'') => 1 } @{$c->{P31}||[]};
      my ($nac) = (($c->{P569}||[])->[0]{mainsnak}{datavalue}{value}{time}||'') =~ /^\+(\d{4})/;
      $q{$id} = 1 if ($tipo{Q5} && $nac && $nac > 1920 && $nac <= (gmtime)[5]+1900-19) || $tipo{Q215380} || $tipo{Q5741069};
    }
  }
  my %f; my @img = map { "File:$_->{pageimage}" } grep { $_->{pageimage} && $q{$_->{pageprops}{wikibase_item}||''} } values %pg;
  if (@img) {
    my $m = pide('https://commons.wikimedia.org/w/api.php', action=>'query', titles=>join('|', @img), prop=>'imageinfo', iiprop=>'url|extmetadata', iiurlwidth=>960) or next;
    for (@{$m->{query}{pages}||[]}) {
      my $i = $_->{imageinfo}[0] or next; my $x = $i->{extmetadata} || {};
      my $lic = $x->{LicenseShortName}{value} || ''; next unless $lic =~ /^(?:CC|Public domain|Attribution)/i;
      (my $n = $_->{title}) =~ s/^File://; $n =~ tr/ /_/;
      $f{$n} = { i=>($i->{thumburl} =~ s{\?.*}{}r), a=>corta(limpia($x->{Artist}{value}) || 'Autor en Wikimedia', 60), l=>$lic, w=>($i->{descriptionurl} =~ s{\?.*}{}r) };
    }
  }
  for my $n (@g) {
    my $t = $n; for (1..3) { $t = $a{$t} if $a{$t} }
    my $p = $pg{$t}; $C->{$n} = { v=>$ahora };
    next unless $p && $p->{pageimage} && $q{$p->{pageprops}{wikibase_item}||''};
    (my $k = $p->{pageimage}) =~ tr/ /_/; next unless $f{$k};
    my $b = limpia($p->{extract}); $b =~ s{[\x{200b}-\x{200f}\x{feff}]}{}g; $b =~ s/\s*\([^()]*\)//g; $b =~ s/\[[^\]]*\]//g; $b =~ s/ ([,.;])/$1/g;
    if (length $b > 600) { $b = substr($b, 0, 600); $b =~ s/^(.{150,}[.])\s.*$/$1/s or $b = corta($b, 590) }
    (my $nom = $t) =~ s/ \(.*//;
    $C->{$n}{p} = { n=>$nom, b=>$b, u=>'https://es.wikipedia.org/wiki/'.($t =~ tr/ /_/r), %{$f{$k}} };
  }
}
my %P;
for my $o (@todo) {
  my ($x) = grep { $_ && $_->{p} } map { $C->{$_} } nombres($o->{t});
  next unless $x; $o->{q} = $x->{p}{n}; $P{$x->{p}{n}} = $x->{p};
}
print STDERR 'Con foto: ', scalar(grep { $_->{q} } @todo), ' de ', scalar(@todo), "\n";
sub guarda { my ($n, $d) = @_; open(my $o, '>', $n) or die $!; print $o $J->encode($d); close $o }
guarda('personas.json', $C);
guarda('titulares.json', { actualizado => $ahora, noticias => \@todo, personas => \%P });
