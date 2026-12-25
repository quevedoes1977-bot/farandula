#!/usr/bin/perl
# Noticias: artículos completos con licencia libre (The Conversation, CC BY-ND, y Global Voices, CC BY) y titulares con
# extracto de otros medios (RSS públicos). Fotos libres de Wikimedia. Escribe noticias.json y completos_noticias.json
use strict; use warnings; use utf8;
use Encode qw(decode encode); use JSON::PP; use Time::Local qw(timegm);

# Medio, sección, RSS, máximo de titulares
my @FUENTES = (
  ['Diario Libre',        'R. Dominicana', 'https://www.diariolibre.com/rss/portada.xml', 8],
  ['El Nuevo Diario',     'R. Dominicana', 'https://elnuevodiario.com.do/feed/', 6],
  ['N Digital',           'R. Dominicana', 'https://n.com.do/feed/', 5],
  ['BBC Mundo',           'Mundo',         'https://feeds.bbci.co.uk/mundo/rss.xml', 8],
  ['Diario Libre',        'Mundo',         'https://www.diariolibre.com/rss/mundo.xml', 6],
  ['ABC',                 'Mundo',         'https://www.abc.es/rss/2.0/internacional/', 5],
  ['El País',             'España',        'https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/portada', 7],
  ['Diario Libre',        'Economía',      'https://www.diariolibre.com/rss/economia.xml', 6],
  ['Diario Libre',        'Deportes',      'https://www.diariolibre.com/rss/deportes.xml', 6],
  ['Marca',               'Deportes',      'https://e00-marca.uecdn.es/rss/portada.xml', 5],
  ['Mundo Deportivo',     'Deportes',      'https://www.mundodeportivo.com/rss/home.xml', 4],
  ['Xataka',              'Tecnología',    'https://www.xataka.com/feedburner.xml', 5],
  ['Hipertextual',        'Tecnología',    'https://hipertextual.com/feed', 4],
);
# Artículos completos: medio, sección por defecto, canal, máximo
my @COMPLETOS = (
  ['The Conversation', 'Sociedad', 'https://theconversation.com/es/articles.atom', 14],
  ['The Conversation', 'Economía', 'https://theconversation.com/es/economia/articles.atom', 5],
  ['The Conversation', 'Ciencia',  'https://theconversation.com/es/ciencia/articles.atom', 5],
  ['The Conversation', 'Ciencia',  'https://theconversation.com/es/medioambiente/articles.atom', 4],
  ['Global Voices',    'Mundo',    'https://es.globalvoices.org/feed/', 8],
);
my ($DIAS, $DIAS_C, $TOTAL) = (2, 21, 60);
# Fuera: violencia explícita, contenido adulto, sorteos y publicidad
my $EXCLUIR = qr/suicid|violaci[oó]n(?:es)? (?:sexual|grupal|a una)|violad[oa]r|abus(?:o|os|ar|ó) sexual|agresi[oó]n(?:es)? sexual|violencia sexual|pederast|pornogr|descuartiz|degoll|decapit|cad[aá]ver|hor[oó]scopo|loter[ií]a|n[uú]meros ganadores|erótic|orgasm|rebaja|chollo|descuento|black friday|cup[oó]n|apuestas|en (?:directo|vivo)|minuto a minuto|gu[ií]a de compra|oferta|a precio de|euros menos/i;
# Apartados de cada medio que no son noticias: compras, televisión y farándula (que ya tiene su página)
my $FUERA_URL = qr{/escaparate/|elpais\.com/television/|/elotromundo/|/farandula/|diariolibre\.com/revista/|marca\.com/(?:ocio|tiramillas|trending|economia|estilo|claro-mx|buzz|television|bienestar|coches-y-motos/trafico)[\w-]*/|xataka\.com/(?:magnet|seleccion|basics)/};
# En sucesos y juicios no se pone cara a nadie: el nombre puede coincidir con otra persona
my $SIN_CARA = qr/deten|arrest|acus|conden|asesin|homicid|mat[oóa]|muer|murió|fallec|narco|fraude|estafa|corrup|juicio|juez|fiscal|c[aá]rcel|prisi[oó]n|pres[oa]\b|roba|robo|ataque|tiroteo|v[ií]ctima|denunci|desaparec|dispar|crimen|delincuen|pandill|secuestr|apuñal|heri/i;
# Tema de la foto, y sección para los artículos completos, según el titular; gana la primera coincidencia
my @TEMAS = (
  ['beisbol',    'Deportes',   qr/\b(?:b[eé]isbol|MLB|lidom|jonr[oó]n\w*|pelotero\w*|Yankees|Mets|Dodgers|Licey|Escogido|[ÁA]guilas|Grandes Ligas)\b/i],
  ['baloncesto', 'Deportes',   qr/\b(?:NBA|baloncesto|basket\w*|Lakers|LeBron|Doncic)\b/i],
  ['futbol',     'Deportes',   qr/\b(?:f[uú]tbol|LaLiga|Champions|Mundial de|Bar[cç]a|Real Madrid|Atl[eé]tico|Premier|gol|goles|fichaje\w*|Flick|Messi|Mbapp[eé])\b/i],
  ['espacio',    'Ciencia',    qr/\b(?:NASA|espaci(?:o|al|ales)|planeta\w*|galaxia\w*|estrellas?|telescopio|astron\w*|lun(?:a|ar)|Marte|sat[eé]lite\w*|c[uú]mulo)\b/i],
  ['navidad',    '',           qr/\b(?:navid\w*|nochebuena|nochevieja|villancicos?|reyes magos|a[ñn]o nuevo)\b/i],
  ['clima',      'Ciencia',    qr/\b(?:lluvias?|tormentas?|hurac[aá]n\w*|clima|clim[aá]tic\w*|inundaci\w*|COE|vaguada|temporal|borrasca|nevad\w*|sequ[ií]a)\b/i],
  ['tecnologia', 'Tecnología', qr/\b(?:IA|inteligencia artificial|ChatGPT|OpenAI|Google|Apple|iPhone|Android|m[oó]vil(?:es)?|WhatsApp|chips?|robots?|digital(?:es)?|internet|redes sociales|algoritmos?|videojuegos?|app|deepfakes?|Meta|Microsoft)\b/],
  ['energia',    'Economía',   qr/\b(?:energ\w*|el[eé]ctric\w*|petr[oó]leo|combustibles?|gasolina|apag[oó]n\w*|renovables|queroseno)\b/i],
  ['economia',   'Economía',   qr/\b(?:econom\w*|bancos?|bancari[oa]s?|inflaci[oó]n|d[oó]lar(?:es)?|euros?|precios?|presupuest\w*|impuestos?|salari\w*|empresas?|empresarial\w*|inversi\w*|bolsa|exportaci\w*|comerci\w*|ventas|consumo|aranceles)\b/i],
  ['transporte', '',           qr/\b(?:vuelos?|aeropuertos?|avi[oó]n|aviones|aerol[ií]nea\w*|turis\w*|pasajeros|autob[uú]s\w*|tr[aá]nsito|metro|tren(?:es)?)\b/i],
  ['salud',      'Ciencia',    qr/\b(?:hospital\w*|salud|m[eé]dic\w*|medicin\w*|medicament\w*|vacun\w*|dengue|enfermedad\w*|virus|c[aá]ncer|protonterapia)\b/i],
  ['educacion',  'Sociedad',   qr/\b(?:educa\w*|escuelas?|escolar\w*|universi\w*|estudiantes?|profesor\w*|aulas?|docentes?|maestr[oa]s|ni[ñn][oa]s?|aprender)\b/i],
  ['cultura',    'Cultura',    qr/\b(?:libros?|literatura|novelas?|cine|pel[ií]culas?|serie|Netflix|Hollywood|m[uú]sica\w*|museos?|arte|artistas?|p[oó]dcasts?|leer|leyendo|cultural\w*|Frankenstein|Harry Potter)\b/i],
  ['naturaleza', 'Ciencia',    qr/\b(?:bosques?|animales|especies?|biodiversidad|oc[eé]ano\w*|mar|playas?|volc[aá]n\w*|selva|r[ií]os?|ecosistema\w*|ambiental\w*|hongos|pesc\w*|ind[ií]gena\w*)\b/i],
  ['ciencia',    'Ciencia',    qr/\b(?:cient[ií]fic\w*|ciencia|investigador\w*|estudio|f[ií]sica|qu[ií]mica|laboratorio|matem[aá]tic\w*|arque[oó]log\w*|f[oó]sil\w*|cerebro)\b/i],
  ['europa',     'Mundo',      qr/\b(?:UE|Uni[oó]n Europea|europe[oa]s?|Bruselas|Parlamento Europeo)\b/],
  ['eeuu',       'Mundo',      qr/\b(?:EE\. ?UU\.|Estados Unidos|Trump|Washington|Casa Blanca|estadounidense\w*)\b/i],
  ['justicia',   'Sociedad',   qr/\b(?:justicia|juez\w*|jueces|tribunal\w*|juicio|fiscal\w*|Suprem[oa]|condena\w*|ley|leyes|derechos|detenid\w*|arrest\w*|polic\w*|delincuen\w*|fraude)\b/i],
  ['politica',   'Mundo',      qr/\b(?:gobierno|president\w*|elecci\w*|electoral\w*|congreso|senado|diputad\w*|ministr\w*|partidos?|pol[ií]tic\w*|investidura|rey|defensa|votos?)\b/i],
);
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

# Deja solo formato de texto. Fotos y gráficos se quitan: no los cubre la licencia del artículo
sub cuerpo {
  my $s = shift;
  $s =~ s{<figure.*?</figure>}{}gs; $s =~ s{<img[^>]*>}{}g;
  $s =~ s{<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>}{
    my ($c, $e, $r) = ($1, lc $2, $3);
    if ($e eq 'a') { $c ? '</a>' : $r =~ /href="(https?:[^"<>\s]+)"/ ? qq(<a href="$1">) : '<a>' }
    elsif ($e =~ /^(?:p|h2|h3|h4|ul|ol|li|em|strong|blockquote|hr|br|sup|sub)$/) { "<$c$e>" }
    else { '' }
  }ge;
  $s =~ s{<a[^>]*>\s*</a>}{}g;
  $s =~ s{<p>\s*</p>}{}g; $s =~ s/\n\s*\n+/\n/g; $s =~ s/^\s+|\s+$//g;
  return $s;
}
# Quita un nivel de escape: el canal trae el artículo como HTML escapado
sub desescapa { my $s = shift; $s =~ s/&lt;/</g; $s =~ s/&gt;/>/g; $s =~ s/&quot;/"/g; $s =~ s/&#39;|&apos;/'/g; $s =~ s/&amp;/&/g; return $s }

my (@todo, %visto, @enteros, %texto); my $ahora = time; my $bien = 0;
binmode STDERR, ':utf8';
sub lee { my $n = shift; open(my $q, '<', $n) or return; local $/; return eval { JSON::PP->new->utf8->decode(<$q>) } }
sub trae {
  my $u = shift;
  open(my $p, '-|', 'curl', '-sfL', '--compressed', '-m', '25', '-A', 'Mozilla/5.0 (compatible; lector RSS)', $u) or return '';
  my $x = do { local $/; <$p> } // ''; close $p;
  return decode($x =~ /^.{0,200}encoding=["']iso-8859-1/is ? 'iso-8859-1' : 'UTF-8', $x);
}
sub tema { my $t = shift; my ($k) = grep { $t =~ $_->[2] } @TEMAS; return $k }
my $antes = lee('completos_noticias.json') || {};      # firmas ya consultadas
my $estilo = lee('completos.json') || {};              # no repetir los de Estilo de vida
for my $f (@COMPLETOS) {
  my ($medio, $sec, $url, $max) = @$f; my $n = 0; my $x = trae($url);
  while ($x =~ /<(entry|item)>(.*?)<\/\1>/gs) {
    my ($gv, $e) = ($1 eq 'item', $2); last if $n >= $max;
    my ($t) = $e =~ /<title>(.*?)<\/title>/s; my ($d) = $e =~ /<(?:published|pubDate)>(.*?)</;
    my ($l, $id, $c, $r, @a);
    if ($gv) {
      ($l) = $e =~ /<link>(.*?)</; ($id) = $e =~ /[?]p=(\d+)</; $id = "g$id" if $id;
      ($c) = $e =~ /<content:encoded><!\[CDATA\[(.*?)\]\]>/s; ($r) = $e =~ /<description>(.*?)<\/description>/s;
      next unless ($l // '') =~ m{^https://es\.globalvoices\.org/[^\s"'<>]+$};
    } else {
      ($l) = $e =~ /<link rel="alternate"[^>]*href="([^"]+)"/; ($id) = ($l // '') =~ m{^https://theconversation\.com/[\w%-]+-(\d+)$};
      ($c) = $e =~ /<content[^>]*>(.*?)<\/content>/s; ($r) = $e =~ /<summary>(.*?)<\/summary>/s;
      @a = map { limpia($_) } $e =~ /<name>(.*?)<\/name>/gs;
      next unless $e =~ /<rights>[^<]*Creative Commons/ && @a && $c && $id;
      $c = desescapa($c); next unless $c =~ m{counter\.theconversation\.com/content/$id/count};
    }
    ($t, $r) = map { limpia($_) } $t, $r; my $h = fecha($d);
    next unless $id && $h && $c && !$texto{$id} && !$estilo->{$id};
    next if $h > $ahora + 3600 || $h < $ahora - $DIAS_C*86400 || "$t $r" =~ $EXCLUIR || $visto{lc $t};
    next if $c =~ /<(?:iframe|script|table|audio|video)\b/i;      # el texto depende de un gráfico o vídeo
    if ($gv) {
      $c =~ s{<p class='originally-published'>.*?</p>}{}s; $c =~ s{<p[^>]*wp-caption-text.*?</p>}{}gs;
      if (my $v = $antes->{$id}) { @a = @{$v->{a}} }
      else { # autor y traductor están en la página, no en el canal
        my %v; for (trae($l) =~ /contributor-name'>(<span class='credit-label'>.*?<\/a>)/gs) { my ($q, $w) = /credit-label'>(\w+).*?<\/span>.*?<a[^>]*>(.*?)<\/a>/s or next; $w = limpia($w); $w = 'Colaboración invitada' if $w eq 'Guest Contributor'; push @a, ($q =~ /^Trad/ ? "$w (traducción)" : $w) unless $v{"$q$w"}++ }
      }
      next unless grep { !/traducción/ } @a;                      # sin autor no se publica
    }
    $c = cuerpo($c); (my $z = $c) =~ s/<[^>]+>/ /g; my $w = () = $z =~ /\S+/g;
    next if $w < 350 || (() = $z =~ /\b(?:de|que|los|las|una|para)\b/g) < $w/15;     # solo español
    my $k = tema($t);
    $texto{$id} = { h=>$c, a=>\@a }; $visto{lc $t}++; $n++;
    push @enteros, { t=>$t, u=>$l, m=>$medio, p=>$k && $k->[1] && !$gv ? $k->[1] : $sec, k=>$k ? $k->[0] : 'prensa', f=>$h+0, r=>corta($r, 420), c=>$id, n=>int($w/200 + .5) };
  }
  print STDERR "$medio, $sec: $n completos\n";
}
for my $f (@FUENTES) {
  my ($medio, $sec, $url, $max) = @$f; my $x = trae($url); my ($n, @i) = (0);
  while ($x =~ /<item[ >](.*?)<\/item>/gs) {
    my $e = $1;
    my ($t) = $e =~ /<title[^>]*>(.*?)<\/title>/s; my ($l) = $e =~ /<link[^>]*>(.*?)<\/link>/s;
    my ($d) = $e =~ /<(?:pubDate|dc:date)[^>]*>(.*?)<\//s; my ($r) = $e =~ m{<description[^>]*>(.*?)</description>}s;
    ($t, $l, $d, $r) = map { limpia($_) } $t, $l, $d, $r; $r = corta($r, 170); my $h = fecha($d);
    next unless length $t > 15 && $l =~ m{^https://[^\s"'<>]+$} && $h;
    next if $h > $ahora + 3600 || $h < $ahora - $DIAS*86400 || "$t $r" =~ $EXCLUIR || $l =~ $FUERA_URL;
    my $k = tema($t);
    my $s = $l =~ m{elpais\.com/economia/|cincodias} ? 'Economía' : $l =~ m{diariolibre\.com/mundo/} || $e =~ m{<category>[^/]*Internacionales} ? 'Mundo' : $l =~ m{diariolibre\.com/deportes/} ? 'Deportes' : $sec;
    push @i, { t=>$t, u=>$l, m=>$medio, p=>$s, k=>$k ? $k->[0] : {'Deportes'=>'deporte','Economía'=>'economia','Tecnología'=>'tecnologia','R. Dominicana'=>'dominicana'}->{$sec} || 'prensa', f=>$h+0, r=>$r };
  }
  for my $o (sort { $b->{f} <=> $a->{f} } @i) { next if $visto{lc $o->{t}}++; push @todo, $o; last if ++$n >= $max }
  $bien++ if @i; print STDERR "$medio, $sec: $n\n";
}
# Si casi todo falla, se conserva el archivo anterior
die "Muy pocos titulares; no se cambia nada\n" if ($bien < 3 || @todo < 10) && @enteros < 8;
@todo = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @todo;
splice @todo, $TOTAL if @todo > $TOTAL;
@enteros = sort { $b->{f} <=> $a->{f} || $a->{t} cmp $b->{t} } @enteros;
# Dos titulares del día y un artículo completo, por turnos
my (@mez, @e) = (); @e = @enteros;
for my $i (0..$#todo) { push @mez, $todo[$i]; push @mez, shift @e if $i % 2 && @e }
@todo = (@mez, @e);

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
if (open(my $q, '<', 'personas_noticias.json')) { local $/; $C = eval { $J->decode(<$q>) } || {} }
# Se vuelve a consultar cada 30 días
delete @$C{grep { $ahora - ($C->{$_}{v}||0) > 30*86400 } keys %$C};
my (%falta, @falta);
for my $o (@todo) { for (caras($o)) { push @falta, $_ unless $C->{$_} || $falta{$_}++ } }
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
sub caras { my $o = shift; return "$o->{t} $o->{r}" =~ $SIN_CARA ? () : nombres($o->{t}) }
# Primero la cara de quien protagoniza la noticia; si no, una foto del tema. No se repite ninguna
my (%F, %usada); push @{$F{$_->{t}}}, $_ for @{lee('fotos_noticias.json') || []};
for my $o (@todo) {
  my $k = delete $o->{k};
  my ($x) = grep { $_ && $_->{p} && !$usada{$_->{p}{i}} } map { $C->{$_} } caras($o);
  if ($x) { $o->{x} = $x->{p}; $usada{$x->{p}{i}}++; next }
  my $g = $F{$k} or next; my $h = 0; $h = ($h*31 + ord) % 65521 for split //, $o->{u};
  for my $j (0..$#$g) { my $s = $g->[($h+$j) % @$g]; next if $usada{$s->{i}}++; $o->{x} = { map { $_ => $s->{$_} } qw(i a l w) }; last }
}
# Abre con la noticia de actualidad más reciente que tenga foto
my ($i) = grep { $todo[$_]{x} && !$todo[$_]{c} && $todo[$_]{p} =~ m{Dominicana|Mundo} } 0..$#todo;
unshift @todo, splice(@todo, $i, 1) if $i;
print STDERR 'Con foto: ', scalar(grep { $_->{x} } @todo), ' de ', scalar(@todo), "\n";
sub guarda { my ($n, $d) = @_; open(my $o, '>', $n) or die $!; print $o $J->encode($d); close $o }
guarda('personas_noticias.json', $C);
guarda('completos_noticias.json', \%texto) if %texto;
guarda('noticias.json', { actualizado => $ahora, noticias => \@todo });
